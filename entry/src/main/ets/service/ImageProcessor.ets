import { image } from '@kit.ImageKit';
import { fileIo } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { WatermarkStyle, WatermarkConfig } from '../components/WatermarkSettingsPanel';

const TAG: string = 'ImageProcessor';
const LOG_DOMAIN: number = 0xFF00;

/**
 * 滤镜配置
 */
export interface FilterConfig {
  name: string;
  overlay: string;
  opacity: number;
}

/**
 * 预设滤镜列表
 */
export const FILTER_LIST: FilterConfig[] = [
  { name: '原片', overlay: '#000000', opacity: 0 },
  { name: '富士Classic', overlay: '#446633', opacity: 0.18 },
  { name: '柯达Portra400', overlay: '#CC8844', opacity: 0.16 },
  { name: '复古胶片', overlay: '#886644', opacity: 0.22 },
  { name: '港风', overlay: '#CC5533', opacity: 0.17 },
  { name: '奶油色调', overlay: '#FFEEDD', opacity: 0.22 },
  { name: '黑白胶片', overlay: '#333333', opacity: 0.35 }
];

/**
 * 图片处理服务
 * 
 * 功能：
 * 1. 裁切图片为正方形（取景框比例）
 * 2. 应用滤镜效果
 * 3. 添加水印（徕卡风格、白边、时间戳等）
 */
export class ImageProcessor {
  
  /**
   * 处理照片：裁切 + 滤镜 + 添加水印
   * 
   * @param srcUri 源图片 URI
   * @param config 水印配置
   * @param filterIndex 滤镜索引
   * @returns 处理后的 PixelMap，失败返回 null
   */
  async processPhoto(srcUri: string, config: WatermarkConfig, filterIndex: number = 0): Promise<image.PixelMap | null> {
    try {
      hilog.info(LOG_DOMAIN, TAG, `开始处理照片: ${srcUri}`);
      
      // 1. 读取源图片
      const sourceImage: image.ImageSource = await image.createImageSource(srcUri);
      const sourceInfo: image.ImageInfo = await sourceImage.getImageInfo();
      hilog.info(LOG_DOMAIN, TAG, `源图片尺寸: ${sourceInfo.size.width} x ${sourceInfo.size.height}`);
      
      // 2. 解码为 PixelMap
      const decodingOptions: image.DecodingOptions = {
        editable: true,
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888
      };
      let pixelMap: image.PixelMap = await sourceImage.createPixelMap(decodingOptions);
      
      // 3. 裁切为正方形
      pixelMap = await this.cropToSquare(pixelMap);
      hilog.info(LOG_DOMAIN, TAG, '裁切完成');
      
      // 4. 应用滤镜
      if (filterIndex > 0 && filterIndex < FILTER_LIST.length) {
        pixelMap = await this.applyFilter(pixelMap, filterIndex);
        hilog.info(LOG_DOMAIN, TAG, `滤镜应用完成: ${FILTER_LIST[filterIndex].name}`);
      }
      
      // 5. 添加水印
      if (config.style !== WatermarkStyle.NONE) {
        pixelMap = await this.addWatermark(pixelMap, config);
        hilog.info(LOG_DOMAIN, TAG, '水印添加完成');
      }
      
      await sourceImage.release();
      return pixelMap;
    } catch (err) {
      hilog.error(LOG_DOMAIN, TAG, `处理照片失败: ${JSON.stringify(err)}`);
      return null;
    }
  }
  
  /**
   * 裁切图片为正方形（取中间区域）
   */
  private async cropToSquare(pixelMap: image.PixelMap): Promise<image.PixelMap> {
    const info: image.ImageInfo = await pixelMap.getImageInfo();
    const width: number = info.size.width;
    const height: number = info.size.height;
    
    // 取较小边作为正方形边长
    const size: number = Math.min(width, height);
    
    // 计算裁切起点（居中裁切）
    const offsetX: number = Math.floor((width - size) / 2);
    const offsetY: number = Math.floor((height - size) / 2);
    
    hilog.info(LOG_DOMAIN, TAG, `裁切: 原图${width}x${height}, 正方形${size}x${size}, 偏移(${offsetX},${offsetY})`);
    
    // 裁切
    const region: image.Region = {
      x: offsetX,
      y: offsetY,
      size: { width: size, height: size }
    };
    
    await pixelMap.crop(region);
    return pixelMap;
  }
  
  /**
   * 应用滤镜效果
   */
  private async applyFilter(pixelMap: image.PixelMap, filterIndex: number): Promise<image.PixelMap> {
    const filter: FilterConfig = FILTER_LIST[filterIndex];
    if (filter.opacity === 0) {
      return pixelMap;
    }
    
    const info: image.ImageInfo = await pixelMap.getImageInfo();
    const width: number = info.size.width;
    const height: number = info.size.height;
    
    // 解析滤镜颜色
    const overlayColor: number[] = this.hexToRgb(filter.overlay);
    
    // 读取像素数据
    const buffer: ArrayBuffer = new ArrayBuffer(width * height * 4);
    await pixelMap.readPixelsToBuffer(buffer);
    const view: Uint8Array = new Uint8Array(buffer);
    
    // 应用滤镜叠加
    for (let i = 0; i < view.length; i += 4) {
      const r: number = view[i];
      const g: number = view[i + 1];
      const b: number = view[i + 2];
      
      // 混合滤镜颜色
      view[i] = Math.floor(r * (1 - filter.opacity) + overlayColor[0] * filter.opacity);
      view[i + 1] = Math.floor(g * (1 - filter.opacity) + overlayColor[1] * filter.opacity);
      view[i + 2] = Math.floor(b * (1 - filter.opacity) + overlayColor[2] * filter.opacity);
      // Alpha 保持不变
    }
    
    await pixelMap.writeBufferToPixels(buffer);
    return pixelMap;
  }
  
  /**
   * 十六进制颜色转 RGB
   */
  private hexToRgb(hex: string): number[] {
    const result: RegExpExecArray | null = /^#?([a-f\d]{2})([a-f\d]{2})([a-f\d]{2})$/i.exec(hex);
    if (result) {
      return [
        parseInt(result[1], 16),
        parseInt(result[2], 16),
        parseInt(result[3], 16)
      ];
    }
    return [0, 0, 0];
  }
  
  /**
   * 添加水印
   */
  private async addWatermark(pixelMap: image.PixelMap, config: WatermarkConfig): Promise<image.PixelMap> {
    const info: image.ImageInfo = await pixelMap.getImageInfo();
    const width: number = info.size.width;
    const height: number = info.size.height;
    
    switch (config.style) {
      case WatermarkStyle.SIMPLE:
        return await this.addSimpleBorder(pixelMap, width, height);
      
      case WatermarkStyle.LEICA:
        return await this.addLeicaWatermark(pixelMap, width, height, config);
      
      case WatermarkStyle.TIMESTAMP:
        return await this.addTimestampWatermark(pixelMap, width, height, config);
      
      default:
        return pixelMap;
    }
  }
  
  /**
   * 添加简单白边
   */
  private async addSimpleBorder(pixelMap: image.PixelMap, width: number, height: number): Promise<image.PixelMap> {
    // 白边宽度（相对于图片尺寸的比例）
    const borderWidth: number = Math.floor(Math.min(width, height) * 0.04);
    
    // 创建带白边的新图片
    const newWidth: number = width + borderWidth * 2;
    const newHeight: number = height + borderWidth * 2;
    
    // 创建带白边的新图片
    const bufferSize: number = newWidth * newHeight * 4;
    const whiteBuffer: ArrayBuffer = new ArrayBuffer(bufferSize);
    const whiteView: Uint8Array = new Uint8Array(whiteBuffer);
    for (let i = 0; i < whiteView.length; i += 4) {
      whiteView[i] = 255;     // R
      whiteView[i + 1] = 255; // G
      whiteView[i + 2] = 255; // B
      whiteView[i + 3] = 255; // A
    }
    
    const options: image.InitializationOptions = {
      size: { width: newWidth, height: newHeight },
      pixelFormat: image.PixelMapFormat.RGBA_8888,
      editable: true
    };
    
    const newPixelMap: image.PixelMap = await image.createPixelMap(whiteBuffer, options);
    
    // 将原图绘制到新图中心
    const sourceBuffer: ArrayBuffer = new ArrayBuffer(width * height * 4);
    await pixelMap.readPixelsToBuffer(sourceBuffer);
    
    // 写入原图数据到新图对应位置
    const destBuffer: ArrayBuffer = new ArrayBuffer(newWidth * newHeight * 4);
    await newPixelMap.readPixelsToBuffer(destBuffer);
    const destView: Uint8Array = new Uint8Array(destBuffer);
    const sourceView: Uint8Array = new Uint8Array(sourceBuffer);
    
    for (let y = 0; y < height; y++) {
      for (let x = 0; x < width; x++) {
        const srcIdx: number = (y * width + x) * 4;
        const destIdx: number = ((y + borderWidth) * newWidth + (x + borderWidth)) * 4;
        destView[destIdx] = sourceView[srcIdx];
        destView[destIdx + 1] = sourceView[srcIdx + 1];
        destView[destIdx + 2] = sourceView[srcIdx + 2];
        destView[destIdx + 3] = sourceView[srcIdx + 3];
      }
    }
    
    await newPixelMap.writeBufferToPixels(destBuffer);
    return newPixelMap;
  }
  
  /**
   * 添加徕卡风格水印
   */
  private async addLeicaWatermark(
    pixelMap: image.PixelMap, 
    width: number, 
    height: number, 
    config: WatermarkConfig
  ): Promise<image.PixelMap> {
    // 水印区域高度
    const watermarkHeight: number = Math.floor(height * 0.12);
    const newHeight: number = height + watermarkHeight;
    
    // 创建新图片
    const bufferSize: number = width * newHeight * 4;
    const destBuffer: ArrayBuffer = new ArrayBuffer(bufferSize);
    const destView: Uint8Array = new Uint8Array(destBuffer);
    
    // 复制原图数据到上半部分
    const sourceBuffer: ArrayBuffer = new ArrayBuffer(width * height * 4);
    await pixelMap.readPixelsToBuffer(sourceBuffer);
    const sourceView: Uint8Array = new Uint8Array(sourceBuffer);
    
    // 复制原图
    for (let i = 0; i < sourceView.length; i++) {
      destView[i] = sourceView[i];
    }
    
    // 水印区域填充白色
    for (let y = height; y < newHeight; y++) {
      for (let x = 0; x < width; x++) {
        const idx: number = (y * width + x) * 4;
        destView[idx] = 255;     // R
        destView[idx + 1] = 255; // G
        destView[idx + 2] = 255; // B
        destView[idx + 3] = 255; // A
      }
    }
    
    const options: image.InitializationOptions = {
      size: { width: width, height: newHeight },
      pixelFormat: image.PixelMapFormat.RGBA_8888,
      editable: true
    };
    
    const newPixelMap: image.PixelMap = await image.createPixelMap(destBuffer, options);
    
    // TODO: 使用 Canvas 绘制文字水印
    // 由于 HarmonyOS PixelMap 不直接支持文字绘制，
    // 实际项目中需要使用 Drawing 库或 Canvas 组件
    
    hilog.info(LOG_DOMAIN, TAG, `徕卡水印: 尺寸${width}x${newHeight}, 水印高度${watermarkHeight}`);
    return newPixelMap;
  }
  
  /**
   * 添加时间戳水印
   */
  private async addTimestampWatermark(
    pixelMap: image.PixelMap, 
    width: number, 
    height: number, 
    config: WatermarkConfig
  ): Promise<image.PixelMap> {
    // 时间戳水印在图片底部
    const watermarkHeight: number = Math.floor(height * 0.06);
    const newHeight: number = height + watermarkHeight;
    
    // 创建新图片
    const bufferSize: number = width * newHeight * 4;
    const destBuffer: ArrayBuffer = new ArrayBuffer(bufferSize);
    const destView: Uint8Array = new Uint8Array(destBuffer);
    
    // 复制原图数据
    const sourceBuffer: ArrayBuffer = new ArrayBuffer(width * height * 4);
    await pixelMap.readPixelsToBuffer(sourceBuffer);
    const sourceView: Uint8Array = new Uint8Array(sourceBuffer);
    
    // 复制原图
    for (let i = 0; i < sourceView.length; i++) {
      destView[i] = sourceView[i];
    }
    
    // 水印区域填充半透明黑色
    for (let y = height; y < newHeight; y++) {
      for (let x = 0; x < width; x++) {
        const idx: number = (y * width + x) * 4;
        destView[idx] = 30;     // R
        destView[idx + 1] = 30; // G
        destView[idx + 2] = 30; // B
        destView[idx + 3] = 255; // A
      }
    }
    
    const options: image.InitializationOptions = {
      size: { width: width, height: newHeight },
      pixelFormat: image.PixelMapFormat.RGBA_8888,
      editable: true
    };
    
    const newPixelMap: image.PixelMap = await image.createPixelMap(destBuffer, options);
    
    const now: Date = new Date();
    const timestamp: string = `${now.getFullYear()}.${String(now.getMonth() + 1).padStart(2, '0')}.${String(now.getDate()).padStart(2, '0')} ${String(now.getHours()).padStart(2, '0')}:${String(now.getMinutes()).padStart(2, '0')}`;
    hilog.info(LOG_DOMAIN, TAG, `时间戳水印: ${timestamp}`);
    
    return newPixelMap;
  }
  
  /**
   * 从 URI 读取图片为 PixelMap
   */
  async readImageFromUri(uri: string): Promise<image.PixelMap | null> {
    try {
      const source: image.ImageSource = await image.createImageSource(uri);
      const pixelMap: image.PixelMap = await source.createPixelMap({
        editable: true,
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888
      });
      await source.release();
      return pixelMap;
    } catch (err) {
      hilog.error(LOG_DOMAIN, TAG, `读取图片失败: ${JSON.stringify(err)}`);
      return null;
    }
  }
}
