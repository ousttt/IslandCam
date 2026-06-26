import { Constants, FlashMode } from '../common/Constants';
import { CameraService } from '../service/CameraService';
import { DynamicIsland } from '../components/DynamicIsland';
import { OnboardingGuide } from '../components/OnboardingGuide';
import { PolaroidEditor } from '../components/PolaroidEditor';
import { PhotoStorageService } from '../service/PhotoStorageService';
import { PhotoSaver } from '../service/PhotoSaver';
import { DeviceProfile } from '../service/DeviceProfile';
import { ShutterSound } from '../service/ShutterSound';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { promptAction, curves } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { preferences } from '@kit.ArkData';
import { sensor } from '@kit.SensorServiceKit';
import { vibrator } from '@kit.SensorServiceKit';

const TAG: string = 'Index';
const LOG_DOMAIN: number = 0xFF00;

let indexLogPath: string = '';
let indexLogBuffer: string[] = [];
let indexLogFlushTimer: number = -1;

function fileLog(msg: string): void {
  hilog.info(LOG_DOMAIN, TAG, msg);
  if (indexLogPath.length === 0) return;
  indexLogBuffer.push(`[${new Date().toISOString()}] ${msg}`);
  if (indexLogBuffer.length >= 10) {
    flushIndexLog();
  } else if (indexLogFlushTimer === -1) {
    indexLogFlushTimer = setTimeout(() => { flushIndexLog(); }, 500) as number;
  }
}

function flushIndexLog(): void {
  if (indexLogBuffer.length === 0) return;
  const lines: string = indexLogBuffer.join('\n') + '\n';
  indexLogBuffer = [];
  indexLogFlushTimer = -1;
  try {
    const fd: number = fileIo.openSync(indexLogPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.APPEND | fileIo.OpenMode.WRITE_ONLY).fd;
    fileIo.writeSync(fd, lines);
    fileIo.closeSync(fd);
  } catch (_e) {}
}

@Entry
@Component
struct Index {
  @State private isCameraReady: boolean = false;
  @State private flashMode: FlashMode = FlashMode.OFF;
  @State private isFrontCamera: boolean = false;
  @State private zoomRatio: number = 1.0;
  @State private polaroidPhotoUri: string = '';
  @State private isCapturing: boolean = false;
  @State private cameraError: string = '';
  @State private showGallery: boolean = false;
  @State private galleryOffsetX: number = 0;
  @State private galleryDragX: number = 0;
  @State @Watch('onRecentPhotosChange') private recentPhotos: string[] = [];
  @State private photoWallVersion: number = 0; // 保留：DynamicIsland @Prop 仍需监听
  @State private showSettings: boolean = false;
  @State private settingsOffsetX: number = -280;
  @State private selectedPhotoUri: string = '';
  @State private galleryEditMode: boolean = false;
  @State private showGuide: boolean = false;
  @State private showGridOverlay: boolean = false;  // 九宫格辅助线（设置面板控制）
  @State private showWatermark: boolean = false;     // 时间水印
  @State private showPolaroidEditor: boolean = false; // 拍立得编辑器
  @State private previewAspectRatio: number = 4 / 3; // 相机预览宽高比（竖屏有效比）
  @State private photoDetailOffsetX: number = 0;
  @State private photoDetailDragX: number = 0;
  @State private photoDetailScale: number = 0.9;
  @State private photoDetailOpacity: number = 0;
  @State private selectedPhotoIndex: number = 0;
  @State private selectedPhotoVersion: number = 0; // 缓存破坏版本号
  // 按钮弹性缩放
  @State private shutterScale: number = 1.0;
  @State private flashBtnScale: number = 1.0;
  @State private switchBtnScale: number = 1.0;
  @State private closeBtnScale: number = 1.0;
  // 拍立得显影状态
  @State private developProgress: number = 0; // 0=全白未显影，1=完全显影
  @State private developedPhotos: string[] = []; // 已显影完成的照片URI列表
  private developTimer: number = -1; // 自动显影定时器
  private lastShakeTime: number = 0; // 上次晃动时间（防抖用）
  private finalPhotoUris: Record<string, string> = {}; // 预览URI → 滤镜最终URI
  @StorageLink('cameraNeedResume') @Watch('onCameraResumeSignal') cameraNeedResume: boolean = false;
  @StorageLink('cameraNeedStop') @Watch('onCameraStopSignal') cameraNeedStop: boolean = false;

  private xComponentController: XComponentController = new XComponentController();
  private cameraService: CameraService = new CameraService();
  private shutterSound: ShutterSound = new ShutterSound();
  private photoStorageService: PhotoStorageService | null = null;
  private photoSaver: PhotoSaver | null = null;
  private context: common.UIAbilityContext | null = null;

  aboutToAppear(): void {
    const ctx = getContext(this) as common.UIAbilityContext;
    this.context = ctx;
    indexLogPath = `${ctx.cacheDir}/islandcam_log.txt`;
    
    // 初始化照片存储服务
    this.photoStorageService = new PhotoStorageService(ctx);
    this.photoSaver = new PhotoSaver(ctx);
    this.photoStorageService.init().then(async () => {
      // 加载持久化的照片列表
      if (this.photoStorageService) {
        const savedPhotos: string[] = await this.photoStorageService.loadPhotoList();
        if (savedPhotos.length > 0) {
          this.recentPhotos = savedPhotos;
          this.photoWallVersion++;
          fileLog(`从存储加载照片列表，共 ${savedPhotos.length} 张`);
        }
      }
      // 加载已显影照片列表
      try {
        const store = await preferences.getPreferences(ctx, 'islandcam_developed');
        const raw = await store.get('developedPhotos', '[]');
        const parsed: string[] = JSON.parse(raw as string);
        if (parsed.length > 0) {
          this.developedPhotos = parsed;
          fileLog(`从存储加载已显影照片，共 ${parsed.length} 张`);
        }
      } catch (_e) {
        fileLog('加载已显影照片列表失败');
      }
    });

    // 检查是否需要显示引导页
    this.checkGuideStatus(ctx);
    
    this.cameraService.init(ctx);
    this.shutterSound.init(ctx);  // 预加载快门声
    this.cameraService.onPhotoTaken = async (jpegBuffer: ArrayBuffer) => {
      fileLog(`onPhotoTaken 收到 JPEG buffer: ${jpegBuffer.byteLength} bytes`);

      // 🔓 一收到JPEG buffer立刻解锁快门，不等后续处理
      this.isCapturing = false;

      const ts = Date.now();
      const previewPath = `${this.context!.cacheDir}/preview_${ts}.jpg`;
      const finalPath = `${this.context!.cacheDir}/square_${ts}.jpg`;

      try {
        // ===== PHASE 1: 原始 buffer 直接写入 — 不解码不裁切不重编 =====
        // 照片墙 Grid 用 ImageFit.Cover + aspectRatio(1) 自动居中裁切，
        // 非正方形成片完全不影响显示效果，但省掉了全部解码+编码时间
        {
          const pf = fileIo.openSync(previewPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY);
          fileIo.writeSync(pf.fd, jpegBuffer);
          fileIo.closeSync(pf.fd);
        }
        fileLog(`Phase1: 原始JPEG写入完成 ${jpegBuffer.byteLength} bytes`);
      } catch (err) {
        fileLog(`照片写入失败: ${JSON.stringify(err)}`);
        promptAction.showToast({ message: '照片保存失败', duration: 2000 });
        return;
      }

      // 照片墙立即显示（不用 animateTo 包装，无需等 500ms）
      const previewUri = `file://${previewPath}`;
      this.polaroidPhotoUri = previewUri;

      {
        const updated: string[] = [previewUri];
        for (let i = 0; i < this.recentPhotos.length && i < 50; i++) {
          updated.push(this.recentPhotos[i]);
        }
        this.recentPhotos = updated;
        this.photoWallVersion++;
        fileLog('Phase1: 照片墙已立即显示预览图');
      }

      // ===== PHASE 2: 单次解码 + 滤镜 + 编码（优化：只做一次） =====
      (async () => {
        try {
          fileLog('Phase2: 开始单次中等分辨率处理');
          const source = image.createImageSource(jpegBuffer);
          const srcInfo = await source.getImageInfo();
          const srcW = srcInfo.size.width;
          const srcH = srcInfo.size.height;
          fileLog(`Phase2: 原始图信息 ${srcW}x${srcH}`);

          // 按原始比例缩放，长边 1024px（保持比例，不做滤镜处理）
          const LONG_EDGE = 1024;
          let desiredW: number;
          let desiredH: number;
          if (srcW >= srcH) {
            desiredW = LONG_EDGE;
            desiredH = Math.round(srcH * LONG_EDGE / srcW);
          } else {
            desiredH = LONG_EDGE;
            desiredW = Math.round(srcW * LONG_EDGE / srcH);
          }
          fileLog(`Phase2: 目标尺寸 ${desiredW}x${desiredH}`);

          let pm = await source.createPixelMap({
            editable: true,
            desiredPixelFormat: image.PixelMapFormat.RGBA_8888,
            desiredSize: { width: desiredW, height: desiredH }
          });
          await source.release();

          const info = await pm.getImageInfo();
          fileLog(`Phase2: 解码后 ${info.size.width}x${info.size.height}`);

          // 编码JPEG（一次）
          const packer = image.createImagePacker();
          const finalJpeg = await packer.packing(pm, {
            format: 'image/jpeg',
            quality: 88
          });
          await packer.release();
          await pm.release();

          // 写入最终文件
          {
            const ff = fileIo.openSync(finalPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY);
            fileIo.writeSync(ff.fd, finalJpeg);
            fileIo.closeSync(ff.fd);
          }
          const finalUri = `file://${finalPath}`;

          // 记录预览URI → 最终滤镜URI的映射
          this.finalPhotoUris[previewUri] = finalUri;
          fileLog(`Phase2: 映射 ${previewUri} → ${finalUri}`);

          // 更新照片墙：预览图 → 最终滤镜图
          const idx = this.recentPhotos.indexOf(previewUri);
          if (idx !== -1) {
            const newList = [...this.recentPhotos];
            newList[idx] = finalUri;
            this.recentPhotos = newList;
            this.photoWallVersion++;
          }

          // 清理预览临时文件
          try { fileIo.unlinkSync(previewPath); } catch (_e) {}

          fileLog('Phase2: 处理完成');

          // 持久化
          if (this.photoStorageService) {
            this.photoStorageService.savePhotoList(this.recentPhotos);
          }
        } catch (bgErr) {
          fileLog(`Phase2 失败: ${JSON.stringify(bgErr)}`);
          if (this.photoStorageService) {
            this.photoStorageService.savePhotoList(this.recentPhotos);
          }
        }
      })();
    };
  }

  aboutToDisappear(): void {
    this.cameraService.release();
    this.shutterSound.release();
    // 保存照片列表到持久化存储
    if (this.photoStorageService && this.recentPhotos.length > 0) {
      this.photoStorageService.savePhotoList(this.recentPhotos);
    }
  }

  /** 检查引导页是否已被关闭过 */
  private async checkGuideStatus(ctx: common.UIAbilityContext): Promise<void> {
    try {
      const store = await preferences.getPreferences(ctx, 'islandcam_guide');
      const dismissed = await store.get('guide_dismissed', false) as boolean;
      if (!dismissed) {
        this.showGuide = true;
      }
    } catch (_e) {
      // 读取失败则默认显示引导
      this.showGuide = true;
    }
  }

  /** 删除照片 */
  private deletePhoto(uri: string): void {
    const index = this.recentPhotos.indexOf(uri);
    if (index > -1) {
      this.recentPhotos.splice(index, 1);
      // animateTo 让剩余照片平滑移位填补空缺
      animateTo({ duration: 500, curve: curves.springCurve(0, 1, 0.2, 0.8) }, () => {
        this.recentPhotos = [...this.recentPhotos];
        this.photoWallVersion++;
      });
      fileLog(`照片已删除, 剩余 ${this.recentPhotos.length} 张`);

      // 从已显影列表中移除
      const dIdx = this.developedPhotos.indexOf(uri);
      if (dIdx >= 0) {
        this.developedPhotos.splice(dIdx, 1);
        this.saveDevelopedPhotos();
      }

      // 清理 finalPhotoUris 映射
      for (const key of Object.keys(this.finalPhotoUris)) {
        if (this.finalPhotoUris[key] === uri || key === uri) {
          this.finalPhotoUris[key] = '';
        }
      }

      // 保存照片列表到持久化存储
      if (this.photoStorageService) {
        this.photoStorageService.savePhotoList(this.recentPhotos);
      }
    }
  }

  onPageShow(): void {
    this.resumeCameraIfNeeded();
  }

  onPageHide(): void {
    this.cameraService.stopPreview();
  }

  /** EntryAbility 前后台切换信号 */
  private onCameraResumeSignal(): void {
    if (this.cameraNeedResume) {
      fileLog('收到恢复相机信号');
      // 延迟确保 XComponent surface 已就绪
      setTimeout(() => { this.resumeCameraIfNeeded(); }, 500);
      AppStorage.set<boolean>('cameraNeedResume', false);
    }
  }

  /** 后台信号 —— 停止预览释放相机 */
  private onCameraStopSignal(): void {
    if (this.cameraNeedStop) {
      fileLog('收到停止相机信号(进入后台)');
      this.cameraService.stopPreview();
      AppStorage.set<boolean>('cameraNeedStop', false);
    }
  }

  /** 照片墙更新时，同步显影界面的 selectedPhotoUri */
  private onRecentPhotosChange(): void {
    if (this.selectedPhotoUri.length > 0 && this.selectedPhotoIndex < this.recentPhotos.length) {
      const currentUri = this.recentPhotos[this.selectedPhotoIndex];
      // 优先使用滤镜最终版URI
      const finalUri = this.finalPhotoUris[currentUri];
      const targetUri = finalUri ? finalUri : currentUri;
      if (targetUri !== this.selectedPhotoUri) {
        fileLog(`照片墙更新: 同步 selectedPhotoUri → ${targetUri}`);
        this.selectedPhotoUri = targetUri;
        this.selectedPhotoVersion++;
      }
    }
  }

  private async resumeCameraIfNeeded(): Promise<void> {
    if (!this.isCameraReady) {
      fileLog('resumeCameraIfNeeded: 相机未就绪, 跳过');
      return;
    }
    try {
      const surfaceId: string = this.xComponentController.getXComponentSurfaceId();
      fileLog(`resumeCameraIfNeeded: surfaceId=${surfaceId}, 长度=${surfaceId.length}`);
      if (surfaceId && surfaceId.length > 0) {
        await this.cameraService.resumePreview(surfaceId);
        fileLog('resumeCameraIfNeeded: 恢复完成');
      }
    } catch (err) {
      fileLog(`恢复相机失败: ${JSON.stringify(err)}`);
      this.cameraError = '相机恢复失败 点击重试';
    }
  }

  private async initCameraPreview(): Promise<void> {
    this.cameraError = '';
    fileLog('initCameraPreview 开始');
    try {
      await new Promise<void>(resolve => setTimeout(resolve, 200));
      let surfaceId: string = this.xComponentController.getXComponentSurfaceId();
      fileLog(`初始surfaceId: ${surfaceId}, 长度: ${surfaceId.length}`);
      if (!surfaceId || surfaceId.length === 0) {
        for (let i = 0; i < 15; i++) {
          await new Promise<void>(resolve => setTimeout(resolve, 100));
          surfaceId = this.xComponentController.getXComponentSurfaceId();
          if (surfaceId && surfaceId.length > 0) break;
        }
        if (!surfaceId || surfaceId.length === 0) {
          fileLog('无法获取预览表面');
          this.cameraError = '无法获取预览表面';
          return;
        }
      }
      fileLog(`使用surfaceId: ${surfaceId}`);
      await this.cameraService.setupCamera(surfaceId);
      await this.cameraService.startPreview();
      this.isCameraReady = true;
      // 获取预览比例（竖屏下用 height/width 得到有效显示比）
      const pw = this.cameraService.getPreviewWidth();
      const ph = this.cameraService.getPreviewHeight();
      if (pw > 0 && ph > 0) {
        this.previewAspectRatio = ph / pw; // 竖屏有效比
        fileLog(`预览有效比例: ${this.previewAspectRatio.toFixed(2)} (${pw}x${ph})`);
      }
      fileLog('相机预览就绪');
    } catch (err) {
      fileLog(`相机初始化失败: ${JSON.stringify(err)}`);
      this.cameraError = '相机启动失败 点击此处重试';
    }
  }

  private async doCapture(): Promise<void> {
    if (this.isCapturing) return;
    this.isCapturing = true;
    this.shutterSound.play();  // 播放快门声（异步，不等待）
    await this.cameraService.takePhoto();
  }

  private cycleFlashMode(): void {
    this.flashMode = ((this.flashMode + 1) % 3) as FlashMode;
    this.cameraService.setFlashMode(this.flashMode);
  }

  private async switchCamera(): Promise<void> {
    const switched: boolean = await this.cameraService.switchCamera();
    if (switched) {
      this.isFrontCamera = !this.isFrontCamera;
      await new Promise<void>(resolve => setTimeout(resolve, 300));
      const surfaceId: string = this.xComponentController.getXComponentSurfaceId();
      if (surfaceId && surfaceId.length > 0) {
        await this.cameraService.setupCamera(surfaceId);
        await this.cameraService.startPreview();
        // 更新预览比例
        const pw = this.cameraService.getPreviewWidth();
        const ph = this.cameraService.getPreviewHeight();
        if (pw > 0 && ph > 0) {
          this.previewAspectRatio = ph / pw;
        }
      }
    }
  }

  private setZoom(ratio: number): void {
    this.zoomRatio = ratio;
    this.cameraService.setZoomRatio(ratio);
  }

  private openSettings(): void {
    this.showSettings = true;
    animateTo({ duration: 500, curve: curves.springCurve(0, 1, 0.2, 0.8) }, () => {
      this.settingsOffsetX = 0;
    });
  }

  private closeSettings(): void {
    animateTo({ duration: 400, curve: curves.springCurve(0, 1, 0.2, 0.8) }, () => {
      this.settingsOffsetX = -280;
    });
    setTimeout(() => { this.showSettings = false; }, 420);
  }

  private bounceScale(stateName: string): void {
    if (stateName === 'shutter') {
      animateTo({ duration: 100, curve: curves.springCurve(0, 1, 0.4, 0.5) }, () => { this.shutterScale = 0.85; });
      setTimeout(() => { animateTo({ duration: 300, curve: curves.springCurve(0, 1, 0.2, 0.8) }, () => { this.shutterScale = 1.0; }); }, 100);
    } else if (stateName === 'flash') {
      animateTo({ duration: 100, curve: curves.springCurve(0, 1, 0.4, 0.5) }, () => { this.flashBtnScale = 0.85; });
      setTimeout(() => { animateTo({ duration: 300, curve: curves.springCurve(0, 1, 0.2, 0.8) }, () => { this.flashBtnScale = 1.0; }); }, 100);
    } else if (stateName === 'switch') {
      animateTo({ duration: 100, curve: curves.springCurve(0, 1, 0.4, 0.5) }, () => { this.switchBtnScale = 0.85; });
      setTimeout(() => { animateTo({ duration: 300, curve: curves.springCurve(0, 1, 0.2, 0.8) }, () => { this.switchBtnScale = 1.0; }); }, 100);
    } else if (stateName === 'close') {
      animateTo({ duration: 100, curve: curves.springCurve(0, 1, 0.4, 0.5) }, () => { this.closeBtnScale = 0.85; });
      setTimeout(() => { animateTo({ duration: 300, curve: curves.springCurve(0, 1, 0.2, 0.8) }, () => { this.closeBtnScale = 1.0; }); }, 100);
    }
  }

  /** 图库照片微旋转 — 杂乱无章 */
  /** 画廊列数 — 根据设备类型自适应 */
  private getGalleryColumnsTemplate(): string {
    const cols = DeviceProfile.getInstance().getPhotoWallColumns();
    const parts: string[] = [];
    for (let i = 0; i < cols; i++) {
      parts.push('1fr');
    }
    return parts.join(' ');
  }

  private getGalleryPhotoRotateByIndex(index: number): number {
    const angles: number[] = [-7, 5, -4, 8, -6, 3, -8, 6, -3, 7, -5.5, 4.5, -2, 6.5, -7.5];
    return angles[index % angles.length];
  }

  /** 图钉随机颜色 — 每个图钉不同色 */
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

  /** 从文件名提取拍照日期 */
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

  build() {
    Stack({ alignContent: Alignment.Top }) {
      // 背景
      Column()
        .width('100%').height('100%')
        .backgroundColor(Constants.PICO_BODY)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      // 灵动岛
      DynamicIsland({
        flashMode: this.flashMode,
        isFrontCamera: this.isFrontCamera,
        polaroidPhotoUri: this.polaroidPhotoUri,
        recentPhotos: $recentPhotos,
        developedPhotos: this.developedPhotos,
        photoWallVersion: this.photoWallVersion,
        zoomRatio: this.zoomRatio,
        showGridOverlay: this.showGridOverlay,
        xComponentController: this.xComponentController,
        onXComponentLoad: () => { this.initCameraPreview(); },
        onFlashToggle: () => this.cycleFlashMode(),
        onCameraSwitch: () => this.switchCamera(),
        onShutterPress: () => this.doCapture(),
        onGalleryOpen: () => {
          this.showGallery = true;
          this.galleryOffsetX = 0;
          this.galleryDragX = 0;
        },
        onWallPhotoClick: (uri: string, index: number) => {
          // 优先使用滤镜最终版URI
          const finalUri = this.finalPhotoUris[uri];
          this.selectedPhotoUri = finalUri ? finalUri : uri;
          this.selectedPhotoIndex = index;
          this.selectedPhotoVersion++;
          this.photoDetailOffsetX = 0;
          this.photoDetailDragX = 0;
          this.photoDetailScale = 0.85;
          this.photoDetailOpacity = 0;
          animateTo({ duration: 400, curve: curves.springCurve(0, 1, 0.3, 0.7) }, () => {
            this.photoDetailScale = 1.0;
            this.photoDetailOpacity = 1;
          });
        },
        onPhotoDelete: (uri: string) => this.deletePhoto(uri),
        onZoomChange: (ratio: number) => this.setZoom(ratio)
      })

      // 右滑设置提示 - 左上角两道杠
      if (!this.showSettings) {
        Column({ space: 4 }) {
          Divider()
            .width(18)
            .height(2.5)
            .color('rgba(255,255,255,0.8)')
            .borderRadius(1)
          Divider()
            .width(12)
            .height(2.5)
            .color('rgba(255,255,255,0.6)')
            .borderRadius(1)
        }
        .position({ x: 12, y: 56 })
      }

      // 相机错误
      if (this.cameraError.length > 0) {
        Column() {
          Text(this.cameraError)
            .fontSize(13)
            .fontColor(Constants.COLOR_WHITE)
            .padding({ left: 20, right: 20, top: 12, bottom: 12 })
            .backgroundColor(Constants.COLOR_SHUTTER_INNER)
            .borderRadius(20)
            .onClick(() => {
              this.cameraError = '';
              this.initCameraPreview();
            })
        }
        .width('100%').height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      }

      // 图库
      if (this.showGallery) {
        this.GalleryOverlay()
      }

      // 左侧滑设置面板
      if (this.showSettings) {
        this.SettingsPanel()
      }

      // 引导页（最顶层覆盖）
      if (this.showGuide) {
        OnboardingGuide({ showGuide: $showGuide })
      }

      // 照片显影查看
      if (this.selectedPhotoUri.length > 0) {
        this.PhotoDetailView()
      }

      // 拍立得编辑器（最顶层，需在显影界面之上）
      if (this.showPolaroidEditor) {
        PolaroidEditor({
          srcUri: this.selectedPhotoUri,
          onClose: () => {
            this.showPolaroidEditor = false;
          }
        })
      }
    }
    .width('100%').height('100%')
    .backgroundColor(Constants.COLOR_BG)
    .gesture(
      PanGesture({ direction: PanDirection.Right })
        .onActionEnd((event: GestureEvent) => {
          if (this.selectedPhotoUri.length > 0) return; // 显影界面禁用设置滑出
          if (event.offsetX > 60 && !this.showSettings) this.openSettings();
          if (event.offsetX < -60 && this.showSettings) this.closeSettings();
        })
    )
  }

  @Builder
  SettingsPanel() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 半透明遮罩
      Column()
        .width('100%').height('100%')
        .backgroundColor('rgba(0,0,0,0.3)')
        .onClick(() => { this.closeSettings(); })
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      // 设置面板
      Column() {
        Text('设置')
          .fontSize(22)
          .fontColor(Constants.COLOR_TEXT)
          .fontWeight(FontWeight.Bold)
          .padding({ top: 60, bottom: 24, left: 20 })

        // 闪光灯
        Row() {
          Text('闪光灯').fontSize(15).fontColor(Constants.COLOR_TEXT)
          Blank()
          Text(this.flashMode === FlashMode.OFF ? '关闭' : this.flashMode === FlashMode.ON ? '开启' : '自动')
            .fontSize(14).fontColor(Constants.COLOR_ACCENT_DARK).fontWeight(FontWeight.Medium)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .backgroundColor(Constants.COLOR_SURFACE)
            .borderRadius(16)
            .onClick(() => this.cycleFlashMode())
        }
        .width('100%').padding({ left: 20, right: 16, top: 12, bottom: 12 })

        // 切换摄像头
        Row() {
          Text('摄像头').fontSize(15).fontColor(Constants.COLOR_TEXT)
          Blank()
          Text(this.isFrontCamera ? '前置' : '后置')
            .fontSize(14).fontColor(Constants.COLOR_ACCENT_DARK).fontWeight(FontWeight.Medium)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .backgroundColor(Constants.COLOR_SURFACE)
            .borderRadius(16)
            .onClick(() => this.switchCamera())
        }
        .width('100%').padding({ left: 20, right: 16, top: 12, bottom: 12 })

        Divider().width('85%').margin({ left: 20, top: 8, bottom: 8 }).color('rgba(92,61,46,0.1)')

        // 九宫格辅助线
        Row() {
          Text('构图辅助线').fontSize(15).fontColor(Constants.COLOR_TEXT)
          Blank()
          Toggle({ type: ToggleType.Switch, isOn: this.showGridOverlay })
            .onChange((isOn: boolean) => {
              this.showGridOverlay = isOn;
            })
            .selectedColor(Constants.COLOR_ACCENT_DARK)
        }
        .width('100%').padding({ left: 20, right: 16, top: 12, bottom: 12 })

        // 水印
        Row() {
          Text('时间水印').fontSize(15).fontColor(Constants.COLOR_TEXT)
          Blank()
          Toggle({ type: ToggleType.Switch, isOn: this.showWatermark })
            .onChange((isOn: boolean) => {
              this.showWatermark = isOn;
            })
            .selectedColor(Constants.COLOR_ACCENT_DARK)
        }
        .width('100%').padding({ left: 20, right: 16, top: 12, bottom: 12 })

        Divider().width('85%').margin({ left: 20, top: 8, bottom: 8 }).color('rgba(92,61,46,0.1)')

        // 清空照片
        Row() {
          Text('清空照片墙').fontSize(15).fontColor('#CC3333')
          Blank()
          Text(`${this.recentPhotos.length} 张`)
            .fontSize(14).fontColor(Constants.COLOR_TEXT_LIGHT)
        }
        .width('100%').padding({ left: 20, right: 16, top: 12, bottom: 12 })
        .onClick(() => {
          if (this.recentPhotos.length > 0) {
            animateTo({ duration: 300, curve: curves.springCurve(0, 1, 0.2, 0.8) }, () => {
              this.recentPhotos = [];
              this.photoWallVersion++;
            });
            if (this.photoStorageService) {
              this.photoStorageService.clearPhotoList();
            }
            promptAction.showToast({ message: '照片已清空', duration: 1500 });
          }
        })

        Blank()

        // 关于
        Column() {
          Text('IslandCam v1.1 beta')
            .fontSize(11)
            .fontColor(Constants.COLOR_TEXT_LIGHT)
          Text('HarmonyOS NEXT 原生相机')
            .fontSize(10)
            .fontColor(Constants.COLOR_TEXT_LIGHT)
            .opacity(0.6)
            .margin({ top: 2 })
        }
        .alignItems(HorizontalAlign.Start)
        .padding({ bottom: 40, left: 20 })

        // 关闭按钮
        Text('\u2715')
          .fontSize(20)
          .fontColor(Constants.COLOR_TEXT_LIGHT)
          .position({ x: 240, y: 55 })
          .onClick(() => { this.closeSettings(); })
      }
      .width(280)
      .height('100%')
      .backgroundColor(Constants.COLOR_CARD)
      .borderRadius({ topRight: 20, bottomRight: 20 })
      .shadow({ radius: 16, color: 'rgba(0,0,0,0.15)', offsetX: 4, offsetY: 0 })
      .translate({ x: this.settingsOffsetX })
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    }
    .width('100%').height('100%')
  }

  // getPhotoRows 已废弃，改用 Grid + 平铺 ForEach

  @Builder
  GalleryOverlay() {
    Stack({ alignContent: Alignment.Top }) {
      // 暖纸色背景
      Column()
        .width('100%').height('100%')
        .backgroundColor('#3D2B1F')
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      Column() {
        // 顶栏
        Row() {
          // 左侧：编辑模式切换
          Text(this.galleryEditMode ? '完成' : '管理')
            .fontSize(14)
            .fontColor(this.galleryEditMode ? '#FF9800' : '#AAAAAA')
            .fontWeight(FontWeight.Medium)
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .onClick(() => {
              animateTo({ duration: 300, curve: curves.springCurve(0, 1, 0.2, 0.8) }, () => {
                this.galleryEditMode = !this.galleryEditMode;
              });
            })

          Blank()

          // 右侧：关闭图库
          Text('完成')
            .fontSize(14)
            .fontColor('#FF9800')
            .fontWeight(FontWeight.Medium)
            .padding({ left: 12, right: 4, top: 8, bottom: 8 })
            .scale({ x: this.closeBtnScale, y: this.closeBtnScale })
            .onClick(() => {
              this.bounceScale('close');
              animateTo({ duration: 400, curve: curves.springCurve(0, 1, 0.2, 0.8) }, () => {
                this.galleryOffsetX = 400;
              });
              setTimeout(() => {
                this.showGallery = false;
                this.galleryOffsetX = 0;
                this.selectedPhotoUri = '';
                this.galleryEditMode = false;
                fileLog('关闭图库, 准备恢复相机');
                setTimeout(() => { this.resumeCameraIfNeeded(); }, 500);
              }, 350);
            })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 60 })

        // 编辑模式提示
        if (this.galleryEditMode) {
          Text('点击照片上的 ✗ 删除')
            .fontSize(12)
            .fontColor('#888888')
            .margin({ top: 8 })
            .transition(TransitionEffect.OPACITY.animation({ duration: 300, curve: curves.springCurve(0, 1, 0.2, 0.8) }))
        }

        if (this.recentPhotos.length === 0) {
          Column() {
            Text('暂无照片')
              .fontSize(14)
              .fontColor('#666666')
          }
          .width('100%').layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else {
          // 照片网格 — Grid + 平铺 ForEach，新增/删除带过渡动画
          Scroll() {
            Grid() {
              ForEach(this.recentPhotos, (uri: string, index: number) => {
                GridItem() {
                  Stack({ alignContent: Alignment.Top }) {
                    // 纸质照片卡片
                    Column() {
                      Image(uri)
                        .width('100%')
                        .aspectRatio(1)
                        .objectFit(ImageFit.Cover)
                        .borderRadius(1)
                      // 水印日期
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
                    .shadow({ radius: 8, color: 'rgba(92,61,46,0.25)', offsetX: 1, offsetY: 3 })
                    .onClick(() => {
                      if (this.galleryEditMode) {
                        // 编辑模式下不做操作
                      } else {
                        // 优先使用滤镜最终版URI
                        const finalUri = this.finalPhotoUris[uri];
                        this.selectedPhotoUri = finalUri ? finalUri : uri;
                        this.selectedPhotoIndex = index;
                        this.selectedPhotoVersion++;
                        this.photoDetailOffsetX = 0;
                        this.photoDetailDragX = 0;
                        // 入场动画
                        this.photoDetailScale = 0.85;
                        this.photoDetailOpacity = 0;
                        animateTo({ duration: 400, curve: curves.springCurve(0, 1, 0.3, 0.7) }, () => {
                          this.photoDetailScale = 1.0;
                          this.photoDetailOpacity = 1;
                        });
                      }
                    })

                    // 编辑模式：右上角删除角标
                    if (this.galleryEditMode) {
                      Column() {
                        Text('\u2715')
                          .fontSize(10)
                          .fontColor('#FFFFFF')
                          .fontWeight(FontWeight.Bold)
                      }
                      .width(20)
                      .height(20)
                      .borderRadius(10)
                      .backgroundColor('#FF4444')
                      .justifyContent(FlexAlign.Center)
                      .alignItems(HorizontalAlign.Center)
                      .position({ x: '70%', y: 4 })
                      .onClick(() => {
                        this.deletePhoto(uri);
                      })
                      .transition(TransitionEffect.scale({ x: 0, y: 0 }).animation({ duration: 300, curve: curves.springCurve(0, 1, 0.2, 0.8) }))
                    }

                    // 📌图钉（非编辑模式下显示）— 钉在照片上方居中，3D 穿透效果，随机颜色
                    if (!this.galleryEditMode) {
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
                  }
                  .width('100%')
                  .clip(false)
                  .rotate({ angle: this.getGalleryPhotoRotateByIndex(index) })
                }
                .transition(
                  TransitionEffect.scale({ x: 0.3, y: 0.3 })
                    .animation({ duration: 500, curve: curves.springCurve(0, 1, 0.2, 0.8) })
                )
              }, (uri: string) => uri)
            }
            .columnsTemplate(this.getGalleryColumnsTemplate())
            .rowsGap(10)
            .columnsGap(8)
            .width('100%')
            .padding({ left: 14, right: 14, top: 14 })
            .cachedCount(6)
          }
          .width('100%').layoutWeight(1)
        }
      }
      .width('100%').height('100%')
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .translate({ x: this.galleryOffsetX + this.galleryDragX })
      .gesture(
        PanGesture({ direction: PanDirection.Right, distance: 30 })
          .onActionUpdate((e: GestureEvent) => {
            if (e.offsetX > 0 && this.selectedPhotoUri.length === 0) {
              this.galleryDragX = Math.min(200, e.offsetX);
            }
          })
          .onActionEnd((e: GestureEvent) => {
            if (e.offsetX > 80 && this.selectedPhotoUri.length === 0) {
              // 右滑关闭图库
              animateTo({ duration: 350, curve: curves.springCurve(0, 1, 0.2, 0.8) }, () => {
                this.galleryOffsetX = 400;
              });
              setTimeout(() => {
                this.showGallery = false;
                this.galleryOffsetX = 0;
                this.galleryDragX = 0;
                this.galleryEditMode = false;
                fileLog('右滑关闭图库');
                setTimeout(() => { this.resumeCameraIfNeeded(); }, 500);
              }, 300);
            } else {
              // 弹回
              animateTo({ duration: 400, curve: curves.springCurve(0, 1, 0.2, 0.8) }, () => {
                this.galleryDragX = 0;
              });
            }
          })
      )
    }
    .width('100%').height('100%')
  }

  @Builder
  PhotoDetailView() {
    Column() {
      // 顶部导航
      Row() {
        Text('\u2715')
          .fontSize(22)
          .fontColor('#FFFFFF')
          .padding({ left: 16, right: 16, top: 10, bottom: 10 })
          .scale({ x: this.closeBtnScale, y: this.closeBtnScale })
          .onClick(() => {
            this.bounceScale('close');
            this.closePhotoDetail();
          })

        Blank()

        if (this.recentPhotos.length > 1) {
          Text(`${this.selectedPhotoIndex + 1} / ${this.recentPhotos.length}`)
            .fontSize(14)
            .fontColor('rgba(255,255,255,0.7)')
            .fontWeight(FontWeight.Medium)
        }
      }
      .width('100%')
      .padding({ left: 0, right: 16, top: 50 })

      // 中间内容区域 — 拍立得显影效果
      Column() {
        // 拍立得卡片
        Column() {
          // 照片区域
          Stack({ alignContent: Alignment.Center }) {
            Image(this.selectedPhotoUri + '?v=' + this.selectedPhotoVersion)
              .width('100%')
              .aspectRatio(1)
              .objectFit(ImageFit.Cover)
              .borderRadius(2)
              .opacity(this.developProgress)

            Column()
              .width('100%')
              .aspectRatio(1)
              .backgroundColor('#FFFFFF')
              .borderRadius(2)
              .opacity(1 - this.developProgress)
          }
          .width('100%')

          // 卡片底部留白（拍立得风格）
          Column().width('100%').height(24)
        }
        .padding({ top: 6, left: 6, right: 6, bottom: 0 })
        .width('75%')
        .backgroundColor('#FFFEF5')
        .borderRadius(4)
        .shadow({ radius: 16, color: 'rgba(92,61,46,0.3)', offsetX: 2, offsetY: 6 })

        // 显影提示区域（照片外部）
        if (this.developProgress < 1) {
          Column({ space: 6 }) {
            Text('晃动手机加速显影')
              .fontSize(12)
              .fontColor('rgba(255,255,255,0.5)')
            Stack({ alignContent: Alignment.Start }) {
              Column()
                .width(120)
                .height(3)
                .borderRadius(1.5)
                .backgroundColor('rgba(255,255,255,0.15)')
              Column()
                .width(120 * this.developProgress)
                .height(3)
                .borderRadius(1.5)
                .backgroundColor('#D4A574')
            }
          }
          .padding({ top: 16 })
          .alignItems(HorizontalAlign.Center)
        }

        // 左右切换照片
        Row({ space: 20 }) {
          if (this.selectedPhotoIndex > 0) {
            Text('< 上一张')
              .fontSize(13)
              .fontColor('#FFFFFF')
              .padding({ left: 12, right: 12, top: 8, bottom: 8 })
              .borderRadius(16)
              .backgroundColor('rgba(255,255,255,0.1)')
              .onClick(() => {
                this.selectedPhotoIndex--;
                this.selectedPhotoUri = this.recentPhotos[this.selectedPhotoIndex];
                this.startDevelop();
              })
          }
          Blank()
          if (this.selectedPhotoIndex < this.recentPhotos.length - 1) {
            Text('下一张 >')
              .fontSize(13)
              .fontColor('#FFFFFF')
              .padding({ left: 12, right: 12, top: 8, bottom: 8 })
              .borderRadius(16)
              .backgroundColor('rgba(255,255,255,0.1)')
              .onClick(() => {
                this.selectedPhotoIndex++;
                this.selectedPhotoUri = this.recentPhotos[this.selectedPhotoIndex];
                this.startDevelop();
              })
          }
        }
        .width('75%')
        .padding({ top: 12 })

        // 快速显影按钮
        if (this.developProgress < 1) {
          Text('点击快速显影')
            .fontSize(11)
            .fontColor('rgba(255,255,255,0.5)')
            .margin({ top: 8 })
            .onClick(() => { this.finishDevelop(); })
        }
      }
      .layoutWeight(1)
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .onAppear(() => { this.startDevelop(); })

      // 底部操作栏
      Row() {
        Stack({ alignContent: Alignment.Center }) {
          Text('保存到相册')
            .fontSize(14)
            .fontColor('#FFFFFF')
            .fontWeight(FontWeight.Medium)
          SaveButton()
            .width(110).height(36)
            .backgroundColor(Color.Transparent)
            .onClick(async (event: ClickEvent, result: SaveButtonOnClickResult) => {
            if (result === SaveButtonOnClickResult.SUCCESS) {
              try {
                const context = getContext(this) as common.UIAbilityContext;
                const helper = photoAccessHelper.getPhotoAccessHelper(context);
                const newUri = await helper.createAsset(photoAccessHelper.PhotoType.IMAGE, 'jpg');
                const srcFile = await fileIo.open(this.selectedPhotoUri, fileIo.OpenMode.READ_ONLY);
                const buffer = new ArrayBuffer((await fileIo.stat(this.selectedPhotoUri)).size);
                await fileIo.read(srcFile.fd, buffer);
                await fileIo.close(srcFile.fd);
                const destFile = await fileIo.open(newUri, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE);
                await fileIo.write(destFile.fd, buffer);
                await fileIo.close(destFile.fd);
                promptAction.showToast({ message: '已保存到相册', duration: 2000 });
              } catch (_e) {
                promptAction.showToast({ message: '保存失败', duration: 2000 });
              }
            }
          })
        }
        .width(110).height(36)

        Column().width(0.5).height(16).backgroundColor('rgba(255,255,255,0.2)')

        Stack({ alignContent: Alignment.Center }) {
          Text('编辑')
            .fontSize(14)
            .fontColor('#FFFFFF')
            .fontWeight(FontWeight.Medium)
        }
        .width(110).height(36)
        .onClick(() => { this.showPolaroidEditor = true; })

        Column().width(0.5).height(16).backgroundColor('rgba(255,255,255,0.2)')

        Stack({ alignContent: Alignment.Center }) {
          Text('删除')
            .fontSize(14)
            .fontColor('rgba(255,100,100,0.9)')
            .fontWeight(FontWeight.Medium)
        }
        .width(110).height(36)
        .onClick(() => {
          this.deletePhoto(this.selectedPhotoUri);
          this.closePhotoDetail();
        })
      }
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .width('100%')
      .padding({ bottom: 50 })
    }
    .width('100%').height('100%')
    .backgroundColor('rgba(0,0,0,0.85)')
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .scale({ x: this.photoDetailScale, y: this.photoDetailScale })
    .opacity(this.photoDetailOpacity)
    .priorityGesture(
      PanGesture({ direction: PanDirection.Right, distance: 80 })
        .onActionEnd((e: GestureEvent) => {
          if (e.offsetX > 80 && this.selectedPhotoIndex === 0) {
            this.closePhotoDetail();
          }
        })
    )
  }

  /** 关闭照片详情 */
  private closePhotoDetail(): void {
    this.stopDevelop(); // 停止显影
    animateTo({ duration: 300, curve: curves.springCurve(0, 1, 0.2, 0.8) }, () => {
      this.photoDetailScale = 0.85;
      this.photoDetailOpacity = 0;
    });
    setTimeout(() => {
      this.selectedPhotoUri = '';
      this.photoDetailOffsetX = 0;
      this.photoDetailDragX = 0;
      this.photoDetailScale = 1.0;
      this.photoDetailOpacity = 1.0;
    }, 280);
  }

  // ====== 拍立得显影功能 ======

  /** 开始显影流程：自动显影 + 晃动加速 */
  private startDevelop(): void {
    // 如果该照片已经显影过，直接显示
    if (this.developedPhotos.indexOf(this.selectedPhotoUri) >= 0) {
      this.developProgress = 1;
      return;
    }

    this.developProgress = 0; // 从全白开始
    
    // 自动显影：每100ms增加约5%进度，约2秒完成
    this.developTimer = setInterval(() => {
      if (this.developProgress < 1) {
        this.developProgress = Math.min(1, this.developProgress + 0.05);
        if (this.developProgress >= 1) {
          this.onDevelopComplete();
        }
      }
    }, 100) as number;

    // 注册加速度传感器，检测晃动
    try {
      sensor.on(sensor.SensorId.ACCELEROMETER, (data: sensor.AccelerometerResponse) => {
        const magnitude = Math.sqrt(data.x * data.x + data.y * data.y + data.z * data.z);
        // 加速度超过15m/s²（重力9.8 + 晃动）即视为晃动
        if (magnitude > 15 && this.developProgress < 1) {
          const now = Date.now();
          if (now - this.lastShakeTime > 80) { // 80ms防抖
            this.lastShakeTime = now;
            this.developProgress = Math.min(1, this.developProgress + 0.04); // 每次晃动+4%
            if (this.developProgress >= 1) {
              this.onDevelopComplete();
            }
            // 震动反馈
            try { vibrator.startVibration({ type: 'time', duration: 20 }, { id: 0, usage: 'touch' }); } catch (_e) {}
          }
        }
      }, { interval: 20000000 }); // 20ms采样率(Game模式)，响应快
      fileLog('加速度传感器已注册');
    } catch (sensorErr) {
      fileLog(`传感器注册失败: ${JSON.stringify(sensorErr)}`);
    }
  }

  /** 停止显影：取消定时器和传感器监听 */
  private stopDevelop(): void {
    if (this.developTimer !== -1) {
      clearInterval(this.developTimer);
      this.developTimer = -1;
    }
    try {
      sensor.off(sensor.SensorId.ACCELEROMETER);
      fileLog('加速度传感器已注销');
    } catch (_e) {}
  }

  /** 显影完成回调：记录到已显影列表，照片墙会显示实际照片 */
  private onDevelopComplete(): void {
    this.stopDevelop();
    const uri = this.selectedPhotoUri;
    if (uri.length > 0 && this.developedPhotos.indexOf(uri) < 0) {
      this.developedPhotos = [...this.developedPhotos, uri];
      this.saveDevelopedPhotos();
    }
  }

  /** 照片完全显影后，强制完全显影 */
  private finishDevelop(): void {
    this.stopDevelop();
    animateTo({ duration: 300, curve: curves.springCurve(0, 1, 0.3, 0.7) }, () => {
      this.developProgress = 1;
    });
    // 记录为已显影
    const uri = this.selectedPhotoUri;
    if (uri.length > 0 && this.developedPhotos.indexOf(uri) < 0) {
      this.developedPhotos = [...this.developedPhotos, uri];
      this.saveDevelopedPhotos();
    }
  }

  /** 持久化已显影照片列表 */
  private saveDevelopedPhotos(): void {
    try {
      const ctx = this.context;
      if (ctx) {
        preferences.getPreferences(ctx, 'islandcam_developed').then(async (store) => {
          await store.put('developedPhotos', JSON.stringify(this.developedPhotos));
          await store.flush();
          fileLog(`已显影照片列表已保存，共 ${this.developedPhotos.length} 张`);
        });
      }
    } catch (_e) {
      fileLog('保存已显影照片列表失败');
    }
  }
}
