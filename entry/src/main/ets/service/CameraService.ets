import { camera } from '@kit.CameraKit';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { image } from '@kit.ImageKit';
import { FlashMode } from '../common/Constants';
import { DeviceProfile, type ZoomRange } from './DeviceProfile';

const TAG: string = 'CameraService';
const LOG_DOMAIN: number = 0xFF00;

/**
 * 文件日志 —— 异步缓冲写入，避免同步 I/O 阻塞 UI 线程
 */
let logFilePath: string = '';
let logBuffer: string[] = [];
let logFlushTimer: number = -1;

function fileLog(msg: string): void {
  hilog.info(LOG_DOMAIN, TAG, msg);
  if (logFilePath.length === 0) return;
  logBuffer.push(`[${new Date().toISOString()}] ${msg}`);
  // 每 500ms 或积累 10 条刷新一次
  if (logBuffer.length >= 10) {
    flushLog();
  } else if (logFlushTimer === -1) {
    logFlushTimer = setTimeout(() => { flushLog(); }, 500) as number;
  }
}

function flushLog(): void {
  if (logBuffer.length === 0) return;
  const lines: string = logBuffer.join('\n') + '\n';
  logBuffer = [];
  logFlushTimer = -1;
  try {
    const fd: number = fileIo.openSync(logFilePath, fileIo.OpenMode.CREATE | fileIo.OpenMode.APPEND | fileIo.OpenMode.WRITE_ONLY).fd;
    fileIo.writeSync(fd, lines);
    fileIo.closeSync(fd);
  } catch (_e) {}
}

/**
 * 相机服务 —— 使用小尺寸预览 Profile + XComponent
 *
 * 关键策略：使用较小的预览分辨率（640x480），
 * 使 XComponent 原生 surface 不会撑满全屏。
 */
export class CameraService {
  private context: common.UIAbilityContext | null = null;
  private cameraManager: camera.CameraManager | null = null;
  private cameraInput: camera.CameraInput | null = null;
  private captureSession: camera.PhotoSession | null = null;
  private previewOutput: camera.PreviewOutput | null = null;
  private photoOutput: camera.PhotoOutput | null = null;

  /** 预览目标分辨率 —— 使用小尺寸避免 surface 全屏 */
  private previewWidth: number = 640;
  private previewHeight: number = 480;
  /** 预览宽高比（width / height），供外部获取 */
  getPreviewAspectRatio(): number {
    if (this.previewHeight === 0) return 4 / 3;
    return this.previewWidth / this.previewHeight;
  }
  /** 获取预览宽度 */
  getPreviewWidth(): number { return this.previewWidth; }
  /** 获取预览高度 */
  getPreviewHeight(): number { return this.previewHeight; }

  private currentCameraPosition: camera.CameraPosition = camera.CameraPosition.CAMERA_POSITION_BACK;

  public onPhotoTaken: (jpegBuffer: ArrayBuffer) => void = () => {};
  public onPreviewReady: () => void = () => {};

  // ========== 初始化 ==========

  init(context: common.UIAbilityContext): void {
    this.context = context;
    this.cameraManager = camera.getCameraManager(context);
    // 初始化日志文件
    logFilePath = `${context.cacheDir}/islandcam_log.txt`;
    try { fileIo.unlinkSync(logFilePath); } catch (_e) {}
    fileLog('CameraManager 初始化完成');
  }

  // ========== 配置相机 ==========

  async setupCamera(surfaceId: string): Promise<void> {
    if (!this.cameraManager) {
      fileLog('CameraManager 未初始化');
      return;
    }

    try {
      // 1. 选择摄像头
      const cameras: Array<camera.CameraDevice> = this.cameraManager.getSupportedCameras();
      const targetCamera: camera.CameraDevice | null = this.selectCamera(cameras, this.currentCameraPosition);
      if (!targetCamera) {
        fileLog('未找到目标摄像头');
        return;
      }
      fileLog(`选中摄像头: ${targetCamera.cameraId}`);

      // 2. 创建相机输入
      this.cameraInput = this.cameraManager.createCameraInput(targetCamera);
      await this.cameraInput.open();

      // 3. 获取输出能力
      const outputCapability: camera.CameraOutputCapability = this.cameraManager.getSupportedOutputCapability(
        targetCamera, camera.SceneMode.NORMAL_PHOTO
      );

      // 选择最小可用预览分辨率（标准4:3，稳定可靠）
      const previewProfile: camera.Profile = this.selectSmallestProfile(
        outputCapability.previewProfiles
      );
      this.previewWidth = previewProfile.size.width;
      this.previewHeight = previewProfile.size.height;
      fileLog(`预览分辨率: ${this.previewWidth}x${this.previewHeight}`);

      const photoProfile: camera.Profile = outputCapability.photoProfiles[outputCapability.photoProfiles.length - 1];
      fileLog(`拍照分辨率: ${photoProfile.size.width}x${photoProfile.size.height}`);

      // 4. 创建预览输出
      this.previewOutput = this.cameraManager.createPreviewOutput(previewProfile, surfaceId);

      // 查询并记录设备变焦能力
      try {
        if (this.captureSession) {
          const zoomRange = this.captureSession.getZoomRatioRange();
          if (zoomRange && zoomRange.length >= 2) {
            DeviceProfile.getInstance().setZoomCapability(zoomRange[0], zoomRange[1]);
            fileLog(`设备变焦范围: ${zoomRange[0].toFixed(2)}x - ${zoomRange[1].toFixed(2)}x`);
          }
        }
      } catch (_e) {
        fileLog('查询变焦能力失败，使用默认值');
      }

      // 5. 创建拍照输出
      this.photoOutput = this.cameraManager.createPhotoOutput(photoProfile);
      // 使用 photoAvailable 回调获取原始 JPEG buffer，比 photoAssetAvailable 更可靠
      this.photoOutput.on('photoAvailable', (err: BusinessError, photo: camera.Photo): void => {
        if (err) {
          fileLog(`拍照回调错误: ${JSON.stringify(err)}`);
          return;
        }
        this.handlePhotoBuffer(photo);
      });

      // 6. 创建会话
      this.captureSession = this.cameraManager.createSession(
        camera.SceneMode.NORMAL_PHOTO
      ) as camera.PhotoSession;

      this.captureSession.beginConfig();
      this.captureSession.addInput(this.cameraInput);
      this.captureSession.addOutput(this.previewOutput);
      this.captureSession.addOutput(this.photoOutput);
      await this.captureSession.commitConfig();

      fileLog('相机配置完成');
      this.onPreviewReady();
    } catch (err) {
      fileLog(`setupCamera 异常: ${JSON.stringify(err)}`);
      throw new Error(JSON.stringify(err));
    }
  }

  // ========== 开始/停止预览 ==========

  async startPreview(): Promise<void> {
    try {
      if (this.captureSession) {
        await this.captureSession.start();
        fileLog('预览已启动');
      }
    } catch (err) {
      fileLog(`启动预览失败: ${JSON.stringify(err)}`);
      throw new Error(JSON.stringify(err));
    }
  }

  async stopPreview(): Promise<void> {
    try {
      if (this.captureSession) {
        await this.captureSession.stop();
      }
    } catch (err) {
      fileLog(`停止预览失败: ${JSON.stringify(err)}`);
    }
  }

  /** 尝试恢复预览（后台/覆盖层返回后）—— 完整重建确保可靠 */
  async resumePreview(surfaceId: string): Promise<void> {
    fileLog('resumePreview 开始');
    try {
      // 先停止现有预览
      try { await this.captureSession?.stop(); } catch (_e) {}
    } catch (_e) {}
    try {
      // 完整释放所有资源
      await this.release();
    } catch (_e) {}
    try {
      // 完整重新配置 + 启动
      await this.setupCamera(surfaceId);
      await this.startPreview();
      fileLog('resumePreview 重建成功');
    } catch (err) {
      fileLog(`resumePreview 重建失败: ${JSON.stringify(err)}`);
    }
  }

  // ========== 拍照 ==========

  async takePhoto(): Promise<void> {
    try {
      if (!this.photoOutput) return;
      const settings: camera.PhotoCaptureSetting = {
        quality: camera.QualityLevel.QUALITY_LEVEL_MEDIUM,
        rotation: camera.ImageRotation.ROTATION_0
      };
      fileLog('开始拍照');
      await this.photoOutput.capture(settings);
    } catch (err) {
      fileLog(`拍照失败: ${JSON.stringify(err)}`);
    }
  }

  // ========== 切换前后摄像头 ==========

  async switchCamera(): Promise<boolean> {
    this.currentCameraPosition =
      this.currentCameraPosition === camera.CameraPosition.CAMERA_POSITION_BACK
        ? camera.CameraPosition.CAMERA_POSITION_FRONT
        : camera.CameraPosition.CAMERA_POSITION_BACK;
    await this.release();
    return true;
  }

  // ========== 闪光灯 ==========

  async setFlashMode(mode: FlashMode): Promise<void> {
    try {
      if (!this.captureSession) return;
      const hasFlash: boolean = this.captureSession.hasFlash();
      if (!hasFlash) return;
      let flashMode: camera.FlashMode;
      switch (mode) {
        case FlashMode.ON: flashMode = camera.FlashMode.FLASH_MODE_OPEN; break;
        case FlashMode.AUTO: flashMode = camera.FlashMode.FLASH_MODE_AUTO; break;
        default: flashMode = camera.FlashMode.FLASH_MODE_CLOSE;
      }
      this.captureSession.setFlashMode(flashMode);
    } catch (err) {
      fileLog(`设置闪光灯失败: ${JSON.stringify(err)}`);
    }
  }

  // ========== 变焦 ==========

  async setZoomRatio(ratio: number): Promise<void> {
    try {
      if (!this.captureSession) return;
      const zoomRatioRange: Array<number> = this.captureSession.getZoomRatioRange();
      if (!zoomRatioRange || zoomRatioRange.length < 2) return;
      const minRatio: number = zoomRatioRange[0];
      const maxRatio: number = zoomRatioRange[1];
      const clampedRatio: number = Math.max(minRatio, Math.min(maxRatio, ratio));
      this.captureSession.setZoomRatio(clampedRatio);
      fileLog(`变焦设置为: ${clampedRatio.toFixed(2)}x (范围 ${minRatio.toFixed(1)}-${maxRatio.toFixed(1)})`);
    } catch (err) {
      fileLog(`设置变焦失败: ${JSON.stringify(err)}`);
    }
  }

  /** 获取当前设备的变焦能力 */
  getZoomRange(): ZoomRange | null {
    try {
      if (!this.captureSession) return null;
      const range = this.captureSession.getZoomRatioRange();
      if (range && range.length >= 2) {
        const result: ZoomRange = { min: range[0], max: range[1] };
        return result;
      }
    } catch (_e) {}
    return null;
  }

  getCurrentPosition(): camera.CameraPosition {
    return this.currentCameraPosition;
  }

  // ========== 释放资源 ==========

  async release(): Promise<void> {
    fileLog('释放相机资源');
    try {
      await this.captureSession?.stop();
      await this.captureSession?.release();
      await this.cameraInput?.close();
      await this.previewOutput?.release();
      await this.photoOutput?.release();
    } catch (err) {
      fileLog(`释放资源异常: ${JSON.stringify(err)}`);
    } finally {
      this.captureSession = null;
      this.cameraInput = null;
      this.previewOutput = null;
      this.photoOutput = null;
    }
  }

  // ========== 内部方法 ==========

  private selectCamera(
    cameras: Array<camera.CameraDevice>,
    position: camera.CameraPosition
  ): camera.CameraDevice | null {
    for (const cam of cameras) {
      if (cam.cameraPosition === position) return cam;
    }
    return cameras.length > 0 ? cameras[0] : null;
  }

  /** 选择最小的预览 Profile（像素数最少），减少 surface 全屏的可能性 */
  private selectSmallestProfile(profiles: Array<camera.Profile>): camera.Profile {
    let smallest: camera.Profile = profiles[0];
    let smallestPixels: number = Number.MAX_VALUE;
    for (const p of profiles) {
      const pixels: number = p.size.width * p.size.height;
      if (pixels < smallestPixels) {
        smallestPixels = pixels;
        smallest = p;
      }
    }
    return smallest;
  }

  /**
   * 选择最接近1:1正方形比例的预览分辨率
   * 优先选正方形或接近正方形的 profile，保证取景框与成片一致
   * 在接近1:1的候选中，选分辨率适中的（不低于480p）
   */
  private selectSquarestProfile(profiles: Array<camera.Profile>): camera.Profile {
    let best: camera.Profile = profiles[0];
    let bestScore: number = Number.MAX_VALUE;

    for (const p of profiles) {
      const w = p.size.width;
      const h = p.size.height;
      if (w === 0 || h === 0) continue;
      const ratio = w / h;
      const ratioDiff = Math.abs(ratio - 1.0);
      // 惩罚非正方形比例，奖励适中分辨率
      const minEdge = Math.min(w, h);
      const resolutionPenalty = minEdge < 480 ? 2.0 : (minEdge > 1080 ? 0.5 : 0);
      const score = ratioDiff + resolutionPenalty;

      if (score < bestScore) {
        bestScore = score;
        best = p;
      }
    }

    fileLog(`选择正方形预览: ${best.size.width}x${best.size.height} (ratio=${(best.size.width / best.size.height).toFixed(2)}, score=${bestScore.toFixed(2)})`);
    return best;
  }

  /**
   * 处理拍照 buffer —— 从 camera.Photo 中提取 JPEG 数据
   *
   * photoAvailable 回调提供 camera.Photo 对象，通过 getComponent
   * 获取 JPEG buffer，这是最可靠的图片数据获取方式。
   * 不再依赖 PhotoAsset URI（媒体库 URI 创建 ImageSource 不可靠）。
   */
  private handlePhotoBuffer(photo: camera.Photo): void {
    fileLog('handlePhotoBuffer 开始');
    try {
      const imageObj: image.Image = photo.main;
      imageObj.getComponent(image.ComponentType.JPEG, (err: BusinessError, component: image.Component): void => {
        if (err || !component) {
          fileLog(`getComponent 失败: ${JSON.stringify(err)}`);
          imageObj.release();
          return;
        }
        if (!component.byteBuffer || component.byteBuffer.byteLength === 0) {
          fileLog('byteBuffer 为空');
          imageObj.release();
          return;
        }
        const jpegBuffer: ArrayBuffer = component.byteBuffer;
        fileLog(`获取 JPEG buffer 成功: ${jpegBuffer.byteLength} bytes`);

        // 传递 buffer 给 UI 层进行裁切和保存
        this.onPhotoTaken(jpegBuffer);

        // 必须释放，否则后续拍照无法获取 buffer
        imageObj.release();
      });
    } catch (e) {
      fileLog(`handlePhotoBuffer 异常: ${e}`);
    }
  }
}
