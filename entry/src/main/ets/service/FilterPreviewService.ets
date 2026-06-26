import { image } from '@kit.ImageKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FilmStyle, FilmSimulation } from './FilmSimulation';

const TAG: string = 'FilterPreviewService';
const LOG_DOMAIN: number = 0xFF00;

/**
 * 滤镜预览服务
 * 定期从相机预览surface截取帧，应用滤镜后显示
 */
export class FilterPreviewService {
  private previewTimer: number = -1;
  private currentStyle: FilmStyle = FilmStyle.NONE;
  private surfaceId: string = '';
  private onPreviewUpdate: ((pixelMap: image.PixelMap | null) => void) | null = null;
  private isRunning: boolean = false;
  
  // 预览更新间隔（毫秒）- 200ms = 5fps，平衡性能和流畅度
  private readonly UPDATE_INTERVAL: number = 200;
  
  // 预览尺寸（较小的尺寸提高性能）
  private readonly PREVIEW_WIDTH: number = 320;
  private readonly PREVIEW_HEIGHT: number = 320;
  
  /**
   * 初始化服务
   */
  init(surfaceId: string, onPreviewUpdate: (pixelMap: image.PixelMap | null) => void): void {
    this.surfaceId = surfaceId;
    this.onPreviewUpdate = onPreviewUpdate;
    hilog.info(LOG_DOMAIN, TAG, `FilterPreviewService 初始化, surfaceId: ${surfaceId}`);
  }
  
  /**
   * 设置当前滤镜风格
   */
  setFilmStyle(style: FilmStyle): void {
    this.currentStyle = style;
    hilog.info(LOG_DOMAIN, TAG, `滤镜风格设置为: ${FilmSimulation.getStyleName(style)}`);
    
    // 如果设置为NONE，立即停止预览并清除
    if (style === FilmStyle.NONE) {
      this.stop();
      if (this.onPreviewUpdate) {
        this.onPreviewUpdate(null);
      }
    } else if (this.surfaceId.length > 0) {
      // 否则启动预览
      this.start();
    }
  }
  
  /**
   * 更新surfaceId
   */
  updateSurfaceId(surfaceId: string): void {
    this.surfaceId = surfaceId;
    if (this.currentStyle !== FilmStyle.NONE && surfaceId.length > 0) {
      this.start();
    }
  }
  
  /**
   * 启动预览
   */
  start(): void {
    if (this.isRunning) return;
    if (this.surfaceId.length === 0) {
      hilog.warn(LOG_DOMAIN, TAG, 'surfaceId为空，无法启动预览');
      return;
    }
    if (this.currentStyle === FilmStyle.NONE) {
      hilog.info(LOG_DOMAIN, TAG, '滤镜为NONE，不启动预览');
      return;
    }
    
    this.isRunning = true;
    hilog.info(LOG_DOMAIN, TAG, '启动滤镜预览');
    
    // 立即执行一次
    this.captureAndProcess();
    
    // 启动定时器
    this.previewTimer = setInterval(() => {
      this.captureAndProcess();
    }, this.UPDATE_INTERVAL) as number;
  }
  
  /**
   * 停止预览
   */
  stop(): void {
    if (!this.isRunning) return;
    
    this.isRunning = false;
    if (this.previewTimer !== -1) {
      clearInterval(this.previewTimer);
      this.previewTimer = -1;
    }
    hilog.info(LOG_DOMAIN, TAG, '停止滤镜预览');
  }
  
  /**
   * 释放资源
   */
  release(): void {
    this.stop();
    this.onPreviewUpdate = null;
    hilog.info(LOG_DOMAIN, TAG, 'FilterPreviewService 释放');
  }
  
  /**
   * 截取预览帧并应用滤镜
   */
  private async captureAndProcess(): Promise<void> {
    if (this.surfaceId.length === 0) return;
    if (this.currentStyle === FilmStyle.NONE) return;
    
    try {
      // 从surface截取帧
      const pixelMap = await image.createPixelMapFromSurface(this.surfaceId, {
        size: { width: this.PREVIEW_WIDTH, height: this.PREVIEW_HEIGHT },
        x: 0,
        y: 0
      });
      
      if (!pixelMap) {
        hilog.warn(LOG_DOMAIN, TAG, '截取预览帧失败');
        return;
      }
      
      // 应用滤镜
      const filteredMap = await FilmSimulation.apply(pixelMap, this.currentStyle);
      
      // 释放原图
      await pixelMap.release();
      
      // 回调更新
      if (this.onPreviewUpdate) {
        this.onPreviewUpdate(filteredMap);
      }
      
    } catch (err) {
      // 静默失败，避免日志刷屏
      // hilog.error(LOG_DOMAIN, TAG, `滤镜预览处理失败: ${JSON.stringify(err)}`);
    }
  }
}
