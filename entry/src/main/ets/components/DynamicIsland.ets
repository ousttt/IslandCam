import { Constants, FlashMode, IslandState } from '../common/Constants';
import { display, curves } from '@kit.ArkUI';
import media from '@ohos.multimedia.media';
import { vibrator } from '@kit.SensorServiceKit';
import { DeviceProfile, FoldStatus } from '../service/DeviceProfile';

interface CapsuleInfo {
  centerX: number;
  bottomY: number;
  width: number;
}

/**
 * IslandCam 灵动岛
 *
 * - 全屏任意区域下滑拉出取景框
 * - 半透明彩色按钮 + backdropBlur 虚化出现
 * - 照片墙随下拉同步滑动
 * - 快门音效 + 拍立得打印动画（从取景框向下滑出）
 */
@Component
export struct DynamicIsland {
  @State private islandState: IslandState = IslandState.COLLAPSED;
  @State private dragOffsetY: number = 0;
  @State private cardOpacity: number = 0;
  // 拍立得打印动画（两段式：弹出 → 飞入照片墙）
  @State private printPhotoUri: string = '';
  @State private printOpacity: number = 0;
  @State private printLeft: number = 0; // 卡片 .offset x
  @State private printTop: number = 0; // 卡片 .offset y
  @State private printW: number = 0; // 卡片宽度
  @State private printH: number = 0; // 卡片高度
  @State private printImageOpacity: number = 0; // 相片显影度 0→1
  @State private printScale: number = 1;
  @State private printRotate: number = 0;
  @State private photoWallOpacity: number = 0; // 照片墙渐入动画
  @State private showFlashEffect: boolean = false; // 取景框闪光效果
  // 屏幕尺寸
  private screenWidth: number = 390;
  private screenHeight: number = 844;

  @Prop flashMode: FlashMode = FlashMode.OFF;
  @Prop isFrontCamera: boolean = false;
  @Prop @Watch('onPhoto') polaroidPhotoUri: string = '';
  @Link recentPhotos: string[];
  @Prop developedPhotos: string[] = [];
  @Prop photoWallVersion: number = 0;
  @Prop zoomRatio: number = 1.0;
  @Prop showGridOverlay: boolean = false;
  @State private showScrollTop: boolean = false;
  @State private showZoomSlider: boolean = false;
  @State private showGrid: boolean = false; // 九宫格辅助线
  @State private timerCountdown: number = 0; // 定时拍照倒计时（0=未启动）
  private photoWallScroller: Scroller = new Scroller();
  private timerInterval: number = -1; // 定时器 ID

  xComponentController: XComponentController = new XComponentController();
  onXComponentLoad: () => void = () => {};
  onFlashToggle: () => void = () => {};
  onCameraSwitch: () => void = () => {};
  onShutterPress: () => void = () => {};
  onGalleryOpen: () => void = () => {};
  onWallPhotoClick: (uri: string, index: number) => void = () => {};
  onRequestCollapse: () => void = () => {};
  onPhotoDelete: (uri: string) => void = () => {};
  onZoomChange: (ratio: number) => void = () => {};
  onTimerShot: (seconds: number) => void = () => {}; // 定时拍照回调

  // 设备配置缓存
  private deviceConfig = DeviceProfile.getInstance().getConfig();
  private zoomCapability = DeviceProfile.getInstance().getZoomCapability();

  aboutToAppear(): void {
    try {
      const info = display.getDefaultDisplaySync();
      this.screenWidth = info.width;
      this.screenHeight = info.height;
      // 使用 DeviceProfile 的设备配置
      this.deviceConfig = DeviceProfile.getInstance().getConfig();
      this.zoomCapability = DeviceProfile.getInstance().getZoomCapability();
    } catch (_e) {}

    // 监听折叠状态变化（折叠屏展开/收起时重新布局）
    DeviceProfile.getInstance().onFoldStatusChange((status: FoldStatus) => {
      this.deviceConfig = DeviceProfile.getInstance().getConfig();
      // 触发重绘
      this.screenWidth = this.deviceConfig.screenWidth;
      this.screenHeight = this.deviceConfig.screenHeight;
    });

    // 照片墙渐入动画
    setTimeout(() => {
      animateTo({ duration: 600, curve: curves.springCurve(0, 1, 0.2, 0.8) }, () => {
        this.photoWallOpacity = 1;
      });
    }, 300);
  }

  // ====== 尺寸计算 ======

  private getViewfinderSize(): number {
    return DeviceProfile.getInstance().getViewfinderSize(this.screenWidth, this.screenHeight);
  }

  private getDragProgress(): number {
    if (this.dragOffsetY <= 0) return 0;
    return Math.min(1, this.dragOffsetY / Constants.DRAG_THRESHOLD);
  }

  private getIslandY(): number {
    return DeviceProfile.getInstance().getIslandCollapsedY();
  }

  /** 获取手机前置胶囊/挖孔区域（无胶囊则回退到状态栏居中） */
  private getCapsuleInfo(): CapsuleInfo {
    return { centerX: this.screenWidth / 2, bottomY: Constants.ISLAND_Y, width: 30 };
  }

  private getFrameWidth(): number {
    const target = this.getViewfinderSize() + 44;
    if (this.islandState === IslandState.COLLAPSED) return Constants.ISLAND_WIDTH_COLLAPSED;
    if (this.islandState === IslandState.DRAGGING) {
      return Constants.ISLAND_WIDTH_COLLAPSED +
        (target - Constants.ISLAND_WIDTH_COLLAPSED) * this.getDragProgress();
    }
    return target;
  }

  private getFrameHeight(): number {
    const target = this.getViewfinderSize() + 46;
    if (this.islandState === IslandState.COLLAPSED) return Constants.ISLAND_HEIGHT_COLLAPSED;
    if (this.islandState === IslandState.DRAGGING) {
      return Constants.ISLAND_HEIGHT_COLLAPSED +
        (target - Constants.ISLAND_HEIGHT_COLLAPSED) * this.getDragProgress();
    }
    return target;
  }

  private getFrameRadius(): number {
    if (this.islandState === IslandState.COLLAPSED) return Constants.ISLAND_RADIUS;
    if (this.islandState === IslandState.DRAGGING) {
      return Constants.ISLAND_RADIUS + (26 - Constants.ISLAND_RADIUS) * this.getDragProgress();
    }
    return 26;
  }

  private getContentOpacity(): number {
    if (this.islandState === IslandState.COLLAPSED) return 0;
    if (this.islandState === IslandState.DRAGGING) {
      return Math.min(1, this.getDragProgress() * 2);
    }
    return 1;
  }

  private getButtonTranslateY(): number {
    const collapsedY = 105;
    const expandedY = this.getFrameHeight() + 5 + 20;
    if (this.islandState === IslandState.COLLAPSED) return collapsedY;
    if (this.islandState === IslandState.DRAGGING) {
      return collapsedY + (expandedY - collapsedY) * this.getDragProgress();
    }
    return expandedY;
  }

  /** 按钮透明度：下拉过程中从模糊到清晰渐显 */
  private getButtonOpacity(): number {
    if (this.islandState === IslandState.COLLAPSED) return 0;
    if (this.islandState === IslandState.DRAGGING) {
      return Math.min(1, Math.max(0, (this.getDragProgress() - 0.15) * 1.8));
    }
    return 1;
  }

  /** 按钮模糊度：下拉过程中从虚化到清晰 */
  private getButtonBlur(): number {
    if (this.islandState === IslandState.COLLAPSED) return 20;
    if (this.islandState === IslandState.DRAGGING) {
      return Math.max(0, 20 * (1 - this.getDragProgress()));
    }
    return 0;
  }

  private getPhotoWallY(): number {
    return this.getButtonTranslateY() + 80;
  }

  /** 照片墙高度比例 — 根据设备类型自适应 */
  private getPhotoWallHeightRatio(): number {
    return DeviceProfile.getInstance().getPhotoWallHeightRatio();
  }

  // ====== 音效 ======

  private playShutterSound(): void {
    try {
      media.createAVPlayer().then((player: media.AVPlayer) => {
        player.on('stateChange', (state: string) => {
          if (state === 'initialized') player.prepare();
          if (state === 'prepared') player.play();
          if (state === 'completed' || state === 'stopped') player.release();
        });
        getContext(this).resourceManager.getRawFd('shutter.mp3').then((fdObj) => {
          player.fdSrc = { fd: fdObj.fd, offset: fdObj.offset, length: fdObj.length };
        }).catch(() => {});
      });
    } catch (_e) {}
  }

  // ====== 拍立得四段式动画 ======

  private onPhoto(): void {
    if (this.polaroidPhotoUri.length > 0) {
      this.showFlashEffect = true;
      setTimeout(() => { this.showFlashEffect = false; }, 80);
      this.playShutterSound();
      this.startPhotoAnimation(this.polaroidPhotoUri);
    }
  }

  /**
   * 鸿蒙风格拍立得打印动画：
   * Phase 1 (700ms): 卡片从胶囊底部弹出展开，照片即刻显现
   * Phase 2 (200ms): 卡片微微呼吸弹性回弹
   * Phase 3 (400ms): 飞入照片墙，spring 归位
   * 
   * 设计要点：
   * - 卡片始终渲染（build 中无 if 块），保证动画连续性
   * - 全部使用 springCurve，鸿蒙系统原生弹性动效
   * - 多重细节：闪光、阴影、旋转、缩放
   */
  private startPhotoAnimation(uri: string): void {
    this.printPhotoUri = uri;
    this.printImageOpacity = 1;       // 照片立即可见
    this.printScale = 1;
    this.printRotate = 0;

    const cap = this.getCapsuleInfo();
    const cx = this.screenWidth / 2;
    const cy = this.screenHeight / 2;
    const CARD_W = 180;
    const CARD_H = 240;

    // 初始状态：胶囊下沿微露一小截
    this.printW = cap.width;
    this.printH = 10;
    this.printLeft = cap.centerX - cap.width / 2;
    this.printTop = cap.bottomY - 10;
    this.printOpacity = 1;

    // ===== Phase 1: 弹出展开 (700ms) =====
    setTimeout(() => {
      animateTo({
        duration: 700,
        curve: curves.springCurve(0.25, 1.1, 0.18, 0.65)
      }, () => {
        this.printW = CARD_W;
        this.printH = CARD_H;
        this.printLeft = cx - CARD_W / 2;
        this.printTop = cy - CARD_H / 2;
      });
    }, 50);

    // ===== Phase 2: 微呼吸弹性归位 (200ms) =====
    setTimeout(() => {
      animateTo({
        duration: 200,
        curve: curves.springCurve(0.15, 1.2, 0.2, 0.5)
      }, () => {
        this.printScale = 1.02;
      });
      setTimeout(() => {
        animateTo({
          duration: 150,
          curve: curves.springCurve(0, 1, 0.3, 0.75)
        }, () => {
          this.printScale = 1.0;
        });
      }, 220);
    }, 800);

    // ===== Phase 3: 飞入照片墙 (400ms) =====
    setTimeout(() => { this.settleToWall(); }, 1200);
  }

  /** Phase 3: 卡片飞入照片墙右下角 */
  private settleToWall(): void {
    const photoSize = 70;
    const pad = 16;
    const targetL = this.screenWidth - pad - photoSize;
    const targetT = this.screenHeight - 130;

    animateTo({
      duration: 400,
      curve: curves.springCurve(0, 1, 0.2, 0.72)
    }, () => {
      this.printW = photoSize;
      this.printH = photoSize;
      this.printLeft = targetL;
      this.printTop = targetT;
      this.printRotate = this.getPhotoRotateByIndex(0);
      this.printOpacity = 0.85;
    });

    setTimeout(() => {
      animateTo({ duration: 150, curve: curves.springCurve(0, 1, 0.3, 0.7) }, () => {
        this.printOpacity = 0;
      });
    }, 400);
  }

  // ====== 展开 & 收起 ======

  private expand(): void {
    animateTo({ duration: 550, curve: curves.springCurve(0, 1, 0.2, 0.8) }, () => {
      this.islandState = IslandState.EXPANDED;
      this.dragOffsetY = 0;
      this.cardOpacity = 1;
    });
  }

  private collapse(): void {
    this.islandState = IslandState.COLLAPSED;
    animateTo({ duration: 500, curve: curves.springCurve(0, 1, 0.2, 0.8) }, () => {
      this.dragOffsetY = 0;
      this.cardOpacity = 0;
    });
  }

  private snapBack(): void {
    animateTo({ duration: 500, curve: curves.springCurve(0, 1, 0.2, 0.8) }, () => {
      this.islandState = IslandState.COLLAPSED;
      this.dragOffsetY = 0;
    });
  }

  // ====== 手势 ======

  private panStart(): void {
    if (this.islandState === IslandState.COLLAPSED) {
      this.islandState = IslandState.DRAGGING;
      this.dragOffsetY = 0;
    }
  }

  private panUpdate(offsetY: number): void {
    if (this.islandState === IslandState.DRAGGING) {
      this.dragOffsetY = Math.max(0, Math.min(offsetY, Constants.DRAG_MAX));
    }
  }

  private panEnd(offsetY: number): void {
    if (this.islandState !== IslandState.DRAGGING) return;
    if (offsetY >= Constants.DRAG_THRESHOLD) this.expand();
    else this.snapBack();
  }

  // ================================================================
  // BUILD
  // ================================================================

  build() {
    Stack() {
      Column() {

      // ====== 上半区：相机 Stack（取景框+按钮+手势层）======
      Stack({ alignContent: Alignment.Top }) {

        // ====== 红色 IslandCam 机身 ======
        Column() {
          Column().width(1).height(this.getFrameHeight() + 20)
          Blank()
          Column().width(1).height(120)
        }
        .width('100%')
        .height('100%')
        .backgroundColor(Constants.PICO_BODY)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
        .alignItems(HorizontalAlign.Center)
        .opacity(this.islandState === IslandState.COLLAPSED ? 0
          : this.islandState === IslandState.DRAGGING
            ? Math.min(1, this.getDragProgress() * 2) : 1)
        .animation({ duration: 400, curve: curves.springCurve(0, 1, 0.2, 0.8) })
        .gesture(
          PanGesture({ direction: PanDirection.Up, distance: 10 })
            .onActionEnd((event: GestureEvent) => {
              if (event.offsetY < -Constants.SWIPE_UP_THRESHOLD && this.islandState === IslandState.EXPANDED) {
                this.collapse();
              }
            })
        )

        // ====== 全屏下拉手势层（收起/拖拽时生效）======
        if (this.islandState !== IslandState.EXPANDED) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('rgba(0,0,0,0.001)')
            .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
            .gesture(
              PanGesture({ direction: PanDirection.Down, distance: 5 })
                .onActionStart(() => { this.panStart(); })
                .onActionUpdate((e: GestureEvent) => { this.panUpdate(e.offsetY); })
                .onActionEnd((e: GestureEvent) => { this.panEnd(e.offsetY); })
            )
        }

        // ====== 黑色取景框框架 — 精致镜头质感 ======
        Column() {
          Stack() {
            XComponent({
              id: 'cameraPreview',
              type: XComponentType.SURFACE,
              controller: this.xComponentController
            })
              .width('100%')
              .height('100%')
              .backgroundColor('#1A1A1A')
              .opacity(this.islandState === IslandState.COLLAPSED ? 0.001 : 1)
              .onLoad(() => { this.onXComponentLoad(); })

            // 九宫格辅助线
            if ((this.showGrid || this.showGridOverlay) && this.islandState === IslandState.EXPANDED) {
              Column() {
                Row().width('100%').height(0.5).backgroundColor('rgba(255,255,255,0.35)')
                Row().layoutWeight(1).width('100%')
                Row().width('100%').height(0.5).backgroundColor('rgba(255,255,255,0.35)')
                Row().layoutWeight(1).width('100%')
                Row().width('100%').height(0.5).backgroundColor('rgba(255,255,255,0.35)')
              }
              .width('100%')
              .height('100%')
              .hitTestBehavior(HitTestMode.None)
              Row() {
                Column().width(0.5).height('100%').backgroundColor('rgba(255,255,255,0.35)')
                Column().layoutWeight(1).height('100%')
                Column().width(0.5).height('100%').backgroundColor('rgba(255,255,255,0.35)')
                Column().layoutWeight(1).height('100%')
                Column().width(0.5).height('100%').backgroundColor('rgba(255,255,255,0.35)')
              }
              .width('100%')
              .height('100%')
              .hitTestBehavior(HitTestMode.None)
            }

            // 定时拍照倒计时
            if (this.timerCountdown > 0) {
              Text(`${this.timerCountdown}`)
                .fontSize(48)
                .fontColor('#FFFFFF')
                .fontWeight(FontWeight.Bold)
                .opacity(0.85)
                .textAlign(TextAlign.Center)
                .width('100%')
                .height('100%')
                .textAlign(TextAlign.Center)
                .hitTestBehavior(HitTestMode.None)
            }

            // 拍照闪光效果（仅限取景框区域）
            if (this.showFlashEffect) {
              Column()
                .width('100%')
                .height('100%')
                .backgroundColor('#FFFFFF')
                .opacity(0.6)
                .hitTestBehavior(HitTestMode.None)
            }

          }
          .width(this.getViewfinderSize())
          .height(this.getViewfinderSize())
          .clip(true)
          .borderRadius(16)
          .border({ width: 6, color: '#1A1A1A' })
          .shadow({ radius: 20, color: 'rgba(0,0,0,0.55)', offsetX: 0, offsetY: 6 })
          .margin({ top: 30 })
          .opacity(this.getContentOpacity())
        }
        .width(this.getFrameWidth())
        .height(this.getFrameHeight())
        .borderRadius(this.getFrameRadius())
        .backgroundColor('#000000')
        .clip(true)
        .alignItems(HorizontalAlign.Center)
        .margin({ top: 5 })
        .animation({ duration: 400, curve: curves.springCurve(0, 1, 0.2, 0.8) })
        .onClick(() => {
          if (this.islandState === IslandState.COLLAPSED) this.expand();
        })
        .gesture(
          // 上滑收起
          PanGesture({ direction: PanDirection.Vertical, distance: 10 })
            .onActionEnd((e: GestureEvent) => {
              if (e.offsetY < -Constants.SWIPE_UP_THRESHOLD && this.islandState === IslandState.EXPANDED) {
                this.collapse();
              }
            })
        )

        // ====== 按钮行 — 快门居中，左右对称 ======
        Row() {
          // ---- 左侧 3 个小按钮 ----
          Row({ space: 8 }) {
            // 闪光灯
            Column() {
              if (this.flashMode === FlashMode.OFF) {
                Stack() {
                  Text('\u26A1')
                    .fontSize(13)
                    .fontColor('rgba(255,255,255,0.9)')
                  Text('/')
                    .fontSize(16)
                    .fontColor('rgba(255,255,255,0.9)')
                    .fontWeight(FontWeight.Bold)
                    .rotate({ angle: -30 })
                }
                .width(20)
                .height(20)
              } else if (this.flashMode === FlashMode.ON) {
                Text('\u26A1')
                  .fontSize(13)
                  .fontColor('#FFD700')
              } else {
                Text('\u26A1')
                  .fontSize(13)
                  .fontColor('rgba(255,255,255,0.9)')
              }
            }
            .size({ width: 36, height: 36 })
            .borderRadius(18)
            .backgroundColor('rgba(255,255,255,0.12)')
            .border({ width: 0.5, color: 'rgba(255,255,255,0.15)' })
            .justifyContent(FlexAlign.Center)
            .onClick(() => { this.onFlashToggle(); })

            // 切换摄像头
            Column() {
              Text('\u21BB')
                .fontSize(15)
                .fontColor('rgba(255,255,255,0.9)')
            }
            .size({ width: 36, height: 36 })
            .borderRadius(18)
            .backgroundColor('rgba(255,255,255,0.12)')
            .border({ width: 0.5, color: 'rgba(255,255,255,0.15)' })
            .justifyContent(FlexAlign.Center)
            .onClick(() => { this.onCameraSwitch(); })

            // 九宫格
            Column() {
              Text('#')
                .fontSize(12)
                .fontColor(this.showGrid ? '#FFD700' : 'rgba(255,255,255,0.9)')
                .fontWeight(FontWeight.Bold)
            }
            .size({ width: 36, height: 36 })
            .borderRadius(18)
            .backgroundColor(this.showGrid ? 'rgba(255,255,255,0.25)' : 'rgba(255,255,255,0.12)')
            .border({ width: 0.5, color: 'rgba(255,255,255,0.15)' })
            .justifyContent(FlexAlign.Center)
            .onClick(() => {
              animateTo({ duration: 200, curve: curves.springCurve(0, 1, 0.35, 0.55) }, () => {
                this.showGrid = !this.showGrid;
              });
            })
          }

          Blank().layoutWeight(1)

          // ---- 快门按钮 — 居中放大 ----
          Column() {
            Column()
              .width(54)
              .height(54)
              .borderRadius(27)
              .border({ width: 3, color: 'rgba(255,255,255,0.9)' })
          }
          .size({ width: 72, height: 72 })
          .borderRadius(36)
          .backgroundColor('rgba(255,255,255,0.12)')
          .border({ width: 0.5, color: 'rgba(255,255,255,0.12)' })
          .justifyContent(FlexAlign.Center)
          .onClick(() => {
            try { vibrator.startVibration({ type: 'time', duration: 30 }, { id: 0, usage: 'touch' }); } catch (_e) {}

            if (this.timerCountdown > 0) {
              let remaining: number = this.timerCountdown;
              const savedCountdown: number = this.timerCountdown;
              this.timerCountdown = remaining;
              if (this.timerInterval !== -1) {
                clearInterval(this.timerInterval);
              }
              this.timerInterval = setInterval(() => {
                remaining--;
                if (remaining <= 0) {
                  clearInterval(this.timerInterval);
                  this.timerInterval = -1;
                  this.timerCountdown = savedCountdown;
                  this.onShutterPress();
                } else {
                  this.timerCountdown = remaining;
                  try { vibrator.startVibration({ type: 'time', duration: 15 }, { id: 0, usage: 'touch' }); } catch (_e) {}
                }
              }, 1000) as number;
            } else {
              this.onShutterPress();
            }
          })

          Blank().layoutWeight(1)

          // ---- 右侧 3 个小按钮 ----
          Row({ space: 8 }) {
            // 缩放预设（点击切换 0.5→1→2→4→6.2）
            Column() {
              Text(this.zoomRatio.toFixed(1) + '×')
                .fontSize(11)
                .fontColor('rgba(255,255,255,0.9)')
                .fontWeight(FontWeight.Bold)
            }
            .size({ width: 36, height: 36 })
            .borderRadius(18)
            .backgroundColor('rgba(255,255,255,0.12)')
            .border({ width: 0.5, color: 'rgba(255,255,255,0.15)' })
            .justifyContent(FlexAlign.Center)
            .onClick(() => {
              const presets: number[] = [0.5, 1, 2, 4, 6.2];
              let nextPreset: number = presets[0];
              for (let i = 0; i < presets.length; i++) {
                if (presets[i] > this.zoomRatio + 0.05) {
                  nextPreset = presets[i];
                  break;
                }
                if (i === presets.length - 1) {
                  nextPreset = presets[0];
                }
              }
              this.onZoomChange(nextPreset);
            })

            // 变焦滑块开关
            Column() {
              Text('⊕')
                .fontSize(15)
                .fontColor('rgba(255,255,255,0.9)')
            }
            .size({ width: 36, height: 36 })
            .borderRadius(18)
            .backgroundColor(this.showZoomSlider ? 'rgba(255,255,255,0.25)' : 'rgba(255,255,255,0.12)')
            .border({ width: 0.5, color: 'rgba(255,255,255,0.15)' })
            .justifyContent(FlexAlign.Center)
            .onClick(() => {
              animateTo({ duration: 200, curve: curves.springCurve(0, 1, 0.35, 0.55) }, () => {
                this.showZoomSlider = !this.showZoomSlider;
              });
            })

            // 定时拍照
            Column() {
              Text(this.timerCountdown > 0 ? `${this.timerCountdown}s` : '⏱')
                .fontSize(this.timerCountdown > 0 ? 10 : 13)
                .fontColor(this.timerCountdown > 0 ? '#FFD700' : 'rgba(255,255,255,0.9)')
                .fontWeight(FontWeight.Medium)
            }
            .size({ width: 36, height: 36 })
            .borderRadius(18)
            .backgroundColor(this.timerCountdown > 0 ? 'rgba(255,255,255,0.25)' : 'rgba(255,255,255,0.12)')
            .border({ width: 0.5, color: 'rgba(255,255,255,0.15)' })
            .justifyContent(FlexAlign.Center)
            .onClick(() => {
              const nextValues: number[] = [0, 3, 5, 10];
              const currentIdx = nextValues.indexOf(this.timerCountdown);
              const nextVal = nextValues[(currentIdx + 1) % nextValues.length];
              animateTo({ duration: 200, curve: curves.springCurve(0, 1, 0.35, 0.55) }, () => {
                this.timerCountdown = nextVal;
              });
            })
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .translate({ x: 0, y: this.getButtonTranslateY() })
        .opacity(this.getButtonOpacity())
        .blur(this.getButtonBlur())
        .animation({ duration: 400, curve: curves.springCurve(0, 1, 0.2, 0.8) })

        // ====== 变焦滑块 — 自适应设备变焦范围 ======
        if (this.showZoomSlider && this.islandState === IslandState.EXPANDED) {
          Column() {
            Row({ space: 8 }) {
              Text(`${this.zoomCapability.minRatio.toFixed(1)}×`)
                .fontSize(12)
                .fontColor('rgba(255,255,255,0.6)')
              Slider({
                value: this.zoomRatio,
                min: this.zoomCapability.minRatio,
                max: this.zoomCapability.maxRatio,
                step: 0.1,
                style: SliderStyle.OutSet
              })
                .width(120)
                .blockColor('#FFFFFF')
                .trackColor('rgba(255,255,255,0.3)')
                .selectedColor('rgba(255,255,255,0.8)')
                .onChange((value: number) => {
                  this.onZoomChange(value);
                })
              Text(`${this.zoomCapability.maxRatio.toFixed(1)}×`)
                .fontSize(12)
                .fontColor('rgba(255,255,255,0.6)')
            }
          }
          .width(200)
          .height(50)
          .backgroundColor('rgba(0,0,0,0.6)')
          .backdropBlur(20)
          .borderRadius(25)
          .justifyContent(FlexAlign.Center)
          .padding({ left: 16, right: 16 })
          .translate({ x: 0, y: this.getButtonTranslateY() - 60 })
          .opacity(this.getButtonOpacity())
          .animation({ duration: 200, curve: curves.springCurve(0, 1, 0.3, 0.7) })
        }

      }
      .width('100%')
      .height(this.islandState === IslandState.EXPANDED ? this.getButtonTranslateY() + 90 : this.getIslandY() + Constants.ISLAND_HEIGHT_COLLAPSED + 10)
      .animation({ duration: 400, curve: curves.springCurve(0, 1, 0.2, 0.8) })

      // ====== 下半区：照片墙 ======
      this.PhotoWall()
    }
    .width('100%')
    .height('100%')

    // ====== 顶层浮动：拍立得打印动画（始终渲染，由 printOpacity 控制可见性）======
    Column() {
      Column() {
        if (this.printPhotoUri.length > 0) {
          Image(this.printPhotoUri)
            .width('100%')
            .aspectRatio(1)
            .objectFit(ImageFit.Cover)
            .borderRadius(3)
            .opacity(this.printImageOpacity)
        }
      }
      .width('100%')
      .padding({ top: 10, left: 10, right: 10, bottom: 70 })
      .backgroundColor('#FFFFF8')
      .borderRadius(4)
    }
    .width(this.printW)
    .height(this.printH)
    .shadow({ radius: 24, color: 'rgba(0,0,0,0.4)', offsetX: 0, offsetY: 12 })
    .opacity(this.printOpacity)
    .scale({ x: this.printScale, y: this.printScale })
    .rotate({ angle: this.printRotate })
    .offset({ x: this.printLeft, y: this.printTop })
    .hitTestBehavior(HitTestMode.None)
  }
  .width('100%')
  .height('100%')
  }

  // ================================================================
  // 照片墙 — 纸质感软木板风格
  // ================================================================

  @Builder
  PhotoWall() {
    Column() {
      // 底层：圆角背景（纯视觉）
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#FFF8DC')
        .borderRadius(16)
        .border({ width: 2, color: 'rgba(180,155,80,0.2)' })
        .position({ x: 0, y: 0 })

      // 上层：内容
      Stack({ alignContent: Alignment.BottomEnd }) {
        Column() {
          // 标题栏
          Row() {
            Text('📷 PHOTOS')
              .fontSize(13)
              .fontColor('#5C3D2E')
              .fontWeight(FontWeight.Bold)
              .letterSpacing(2)
              .opacity(0.85)
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 12, bottom: 6 })

          if (this.recentPhotos.length === 0) {
            // 空状态提示
            Column() {
              Text('📷')
                .fontSize(24)
                .opacity(0.5)
              Text('下拉灵动岛拍照')
                .fontSize(11)
                .fontColor('#8B7355')
                .opacity(0.6)
                .margin({ top: 4 })
            }
            .width('100%')
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
          } else {
            // 照片网格 — Grid 自带滚动
            Grid(this.photoWallScroller) {
              ForEach(this.recentPhotos, (uri: string, index: number) => {
                GridItem() {
                  Stack({ alignContent: Alignment.Top }) {
                    Column() {
                      // 根据显影状态显示照片或白色
                      Stack({ alignContent: Alignment.Center }) {
                        Column()
                          .width('100%')
                          .aspectRatio(1)
                          .backgroundColor('#FFFFFF')
                          .borderRadius(1)
                        if (this.developedPhotos.indexOf(uri) >= 0) {
                          Image(uri)
                            .width('100%')
                            .aspectRatio(1)
                            .objectFit(ImageFit.Cover)
                            .borderRadius(1)
                        }
                      }
                      .width('100%')
                      Text(this.getPhotoDate(uri))
                        .fontSize(7)
                        .fontColor('#8B7355')
                        .opacity(0.7)
                        .width('100%')
                        .textAlign(TextAlign.Center)
                        .padding({ top: 2 })
                    }
                    .width('100%')
                    .padding({ top: 4, left: 4, right: 4, bottom: 4 })
                    .backgroundColor('#FFFEF5')
                    .borderRadius(2)
                    .shadow({ radius: 8, color: 'rgba(92,61,46,0.2)', offsetX: 1, offsetY: 3 })

                    // 📌图钉
                    Column() {
                      Column()
                        .width(12)
                        .height(12)
                        .borderRadius(6)
                        .linearGradient({
                          direction: GradientDirection.Bottom,
                          colors: this.getPinColors(index)
                        })
                        .shadow({ radius: 5, color: 'rgba(0,0,0,0.45)', offsetX: 1, offsetY: 2 })
                      Column()
                        .width(2)
                        .height(8)
                        .backgroundColor('#AAAAAA')
                        .borderRadius(1)
                        .shadow({ radius: 1, color: 'rgba(0,0,0,0.3)', offsetX: 0, offsetY: 1 })
                    }
                    .alignItems(HorizontalAlign.Center)
                    .margin({ top: -6 })
                  }
                  .width('100%')
                  .clip(false)
                  .rotate({ angle: this.getPhotoRotateByIndex(index) })
                  .opacity(index === 0 && this.printOpacity > 0 ? 0 : 1)
                  .animation({ duration: 200, curve: curves.springCurve(0, 1, 0.3, 0.7) })
                  .onClick(() => {
                    this.onWallPhotoClick(uri, index);
                  })
                }
                .transition(
                  TransitionEffect.scale({ x: 0.3, y: 0.3 })
                    .animation({ duration: 500, curve: curves.springCurve(0, 1, 0.2, 0.8) })
                )
              }, (uri: string) => uri)
            }
            .columnsTemplate(this.getPhotoWallColumnsTemplate())
            .rowsGap(6)
            .columnsGap(6)
            .width('100%')
            .layoutWeight(1)
            .cachedCount(6)
            .scrollBar(BarState.Auto)
            .edgeEffect(EdgeEffect.Spring)
            .clip(true)
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .onScrollIndex((first: number) => {
              this.showScrollTop = first > 3;
            })
          }
        }
        .width('100%')
        .height('100%')
        .clip(true)

        // 返回顶部按钮
        if (this.showScrollTop && this.recentPhotos.length > 0) {
          Column() {
            Text('\u2191')
              .fontSize(14)
              .fontColor('#5C3D2E')
          }
          .width(32)
          .height(32)
          .borderRadius(16)
          .backgroundColor('rgba(255,253,245,0.9)')
          .shadow({ radius: 8, color: 'rgba(92,61,46,0.15)', offsetX: 0, offsetY: 2 })
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
          .margin({ right: 12, bottom: 12 })
          .onClick(() => {
            this.photoWallScroller.scrollToIndex(0);
            this.showScrollTop = false;
          })
        }
      }
      .width('100%')
      .height('100%')
      .clip(true)
    }
    .width('92%')
    .layoutWeight(1)
    .shadow({ radius: 20, color: 'rgba(92,61,46,0.12)', offsetX: 0, offsetY: 4 })
    .clip(true)
    .margin({ top: 10, bottom: 10 })
    .opacity(this.photoWallOpacity)
    .animation({ duration: 400, curve: curves.springCurve(0, 1, 0.2, 0.8) })
  }

  /** 每张照片微旋转角度 —— 杂乱无章，像随手钉上去的 */
  private getPhotoRotateByIndex(index: number): number {
    const angles: number[] = [-7, 5, -4, 8, -6, 3, -8, 6, -3, 7, -5.5, 4.5, -2, 6.5, -7.5];
    return angles[index % angles.length];
  }

  /** 图钉随机颜色 —— 每个图钉不同色 */
  private getPinColors(index: number): [string, number][] {
    const palettes: [string, number][][] = [
      [['#FF8888', 0], ['#CC3333', 0.4], ['#991111', 1]],     // 红
      [['#6EB5FF', 0], ['#3388DD', 0.4], ['#1155AA', 1]],     // 蓝
      [['#7DEB7D', 0], ['#33AA33', 0.4], ['#117711', 1]],     // 绿
      [['#FFD06B', 0], ['#DD9922', 0.4], ['#AA6600', 1]],     // 橙
      [['#D88AFF', 0], ['#9933CC', 0.4], ['#6611AA', 1]],     // 紫
      [['#FF7EB3', 0], ['#DD3366', 0.4], ['#AA1144', 1]],     // 粉
      [['#6BDDDD', 0], ['#22AAAA', 0.4], ['#007777', 1]],     // 青
      [['#C8C8C8', 0], ['#888888', 0.4], ['#555555', 1]],     // 银
    ];
    return palettes[index % palettes.length];
  }

  /** 照片墙列数模板 — 根据设备类型自适应 */
  private getPhotoWallColumnsTemplate(): string {
    const cols = DeviceProfile.getInstance().getPhotoWallColumns();
    const parts: string[] = [];
    for (let i = 0; i < cols; i++) {
      parts.push('1fr');
    }
    return parts.join(' ');
  }

  /** 从文件名提取拍照日期 — 文件名格式 square_时间戳.jpg */
  private getPhotoDate(uri: string): string {
    try {
      const match = uri.match(/square_(\d+)/);
      if (match && match[1]) {
        const ts = parseInt(match[1]);
        const d = new Date(ts);
        const month = (d.getMonth() + 1).toString().padStart(2, '0');
        const day = d.getDate().toString().padStart(2, '0');
        const hour = d.getHours().toString().padStart(2, '0');
        const min = d.getMinutes().toString().padStart(2, '0');
        return `${month}/${day} ${hour}:${min}`;
      }
    } catch (_e) {}
    return '';
  }
}
