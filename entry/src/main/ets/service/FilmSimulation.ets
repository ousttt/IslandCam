import { image } from '@kit.ImageKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG: string = 'FilmSimulation';
const LOG_DOMAIN: number = 0xFF00;

/**
 * 胶片模拟风格
 */
export enum FilmStyle {
  NONE = 0,           // 原图
  CLASSIC_CHROME = 1, // 富士 Classic Chrome
  PORTRA_400 = 2,     // 柯达 Portra 400
  CCD_WARM = 3,       // 索尼 CCD 暖调
  KODAK_GOLD = 4,     // 柯达 Gold
  OLYMPUS_VINTAGE = 5,// 奥林巴斯复古
  VELVIA = 6          // 富士 Velvia
}

/**
 * 风格参数
 */
export class StyleParams {
  warmthR: number = 0;
  warmthG: number = 0;
  warmthB: number = 0;
  saturation: number = 256;  // 256 = 1.0
  contrast: number = 256;    // 256 = 1.0
}

/**
 * 胶片模拟服务
 */
export class FilmSimulation {
  private static styleNames: string[] = [
    '原图',
    'Classic Chrome',
    'Portra 400',
    'CCD 暖调',
    'Kodak Gold',
    'Olympus 复古',
    'Velvia 鲜艳'
  ];

  static getStyleName(style: FilmStyle): string {
    const index = style as number;
    if (index >= 0 && index < FilmSimulation.styleNames.length) {
      return FilmSimulation.styleNames[index];
    }
    return '原图';
  }

  static getAllStyles(): FilmStyle[] {
    return [
      FilmStyle.NONE,
      FilmStyle.CLASSIC_CHROME,
      FilmStyle.PORTRA_400,
      FilmStyle.CCD_WARM,
      FilmStyle.KODAK_GOLD,
      FilmStyle.OLYMPUS_VINTAGE,
      FilmStyle.VELVIA
    ];
  }

  /**
   * 应用胶片模拟效果
   * 注意：此函数会创建新的 PixelMap，调用者需要负责释放原来的 PixelMap
   * 
   * 优化策略：
   * 1. 对超大图进行缩放处理，避免内存溢出
   * 2. 分块处理，避免一次性分配大内存
   * 3. 完善错误处理，防止闪退
   */
  static async apply(pixelMap: image.PixelMap, style: FilmStyle): Promise<image.PixelMap | null> {
    if (style === FilmStyle.NONE) {
      hilog.info(LOG_DOMAIN, TAG, '无滤镜，返回原图');
      return null; // 返回 null 表示不需要处理
    }

    try {
      hilog.info(LOG_DOMAIN, TAG, `开始应用滤镜: ${FilmSimulation.getStyleName(style)}`);
      
      const info = await pixelMap.getImageInfo();
      let width = info.size.width;
      let height = info.size.height;
      const totalPixels = width * height;

      hilog.info(LOG_DOMAIN, TAG, `原始图像尺寸: ${width}x${height}, 总像素: ${totalPixels}`);

      // 安全检查：超大图先缩放（超过8MP则缩放到2MP处理）
      const MAX_PROCESS_PIXELS = 8 * 1024 * 1024; // 8MP
      const TARGET_PROCESS_PIXELS = 2 * 1024 * 1024; // 2MP
      let processPixelMap = pixelMap;
      let needReleaseProcess = false;
      
      if (totalPixels > MAX_PROCESS_PIXELS) {
        const scale = Math.sqrt(TARGET_PROCESS_PIXELS / totalPixels);
        const newWidth = Math.floor(width * scale);
        const newHeight = Math.floor(height * scale);
        
        hilog.info(LOG_DOMAIN, TAG, `图像过大，缩放到 ${newWidth}x${newHeight}`);
        
        try {
          processPixelMap = await FilmSimulation.resizePixelMap(pixelMap, newWidth, newHeight);
          needReleaseProcess = true;
          width = newWidth;
          height = newHeight;
        } catch (resizeErr) {
          hilog.error(LOG_DOMAIN, TAG, `缩放失败，尝试原图处理: ${JSON.stringify(resizeErr)}`);
          processPixelMap = pixelMap;
          needReleaseProcess = false;
        }
      }

      // 读取像素数据
      const bufferSize = width * height * 4;
      hilog.info(LOG_DOMAIN, TAG, `准备分配buffer: ${bufferSize} bytes (${(bufferSize / 1024 / 1024).toFixed(2)} MB)`);
      
      const buffer = new ArrayBuffer(bufferSize);
      await processPixelMap.readPixelsToBuffer(buffer);
      
      hilog.info(LOG_DOMAIN, TAG, `像素数据读取完成`);

      const data = new Uint8Array(buffer);
      const params = FilmSimulation.getStyleParams(style);

      hilog.info(LOG_DOMAIN, TAG, `风格参数: R=${params.warmthR}, G=${params.warmthG}, B=${params.warmthB}, sat=${params.saturation}, con=${params.contrast}`);

      // 分块处理，避免长时间阻塞（每处理100行让出一次）
      const CHUNK_ROWS = 100;
      for (let startY = 0; startY < height; startY += CHUNK_ROWS) {
        const endY = Math.min(startY + CHUNK_ROWS, height);
        
        for (let y = startY; y < endY; y++) {
          for (let x = 0; x < width; x++) {
            const i = (y * width + x) * 4;
            
            let r = data[i];
            let g = data[i + 1];
            let b = data[i + 2];

            // 色温偏移
            r = FilmSimulation.clamp(r + params.warmthR);
            g = FilmSimulation.clamp(g + params.warmthG);
            b = FilmSimulation.clamp(b + params.warmthB);

            // 饱和度调整
            const gray = (r * 77 + g * 150 + b * 29) >> 8;
            r = FilmSimulation.clamp(gray + ((r - gray) * params.saturation >> 8));
            g = FilmSimulation.clamp(gray + ((g - gray) * params.saturation >> 8));
            b = FilmSimulation.clamp(gray + ((b - gray) * params.saturation >> 8));

            // 对比度调整
            r = FilmSimulation.clamp(((r - 128) * params.contrast >> 8) + 128);
            g = FilmSimulation.clamp(((g - 128) * params.contrast >> 8) + 128);
            b = FilmSimulation.clamp(((b - 128) * params.contrast >> 8) + 128);

            data[i] = r;
            data[i + 1] = g;
            data[i + 2] = b;
          }
        }
        
        // 让出执行权，避免阻塞
        if (startY + CHUNK_ROWS < height) {
          await new Promise<void>(resolve => setTimeout(resolve, 0));
        }
      }

      hilog.info(LOG_DOMAIN, TAG, `像素处理完成`);

      // 创建新的 PixelMap
      const newPixelMap = await image.createPixelMap(buffer, {
        size: { width: width, height: height },
        pixelFormat: image.PixelMapFormat.RGBA_8888,
        editable: true
      });
      
      hilog.info(LOG_DOMAIN, TAG, '新 PixelMap 创建成功');
      
      // 释放中间处理的PixelMap
      if (needReleaseProcess && processPixelMap !== pixelMap) {
        await processPixelMap.release();
      }
      
      return newPixelMap;
    } catch (err) {
      hilog.error(LOG_DOMAIN, TAG, `胶片模拟失败: ${JSON.stringify(err)}`);
      // 确保不会因为异常导致闪退，返回null让调用者使用原图
      return null;
    }
  }
  
  /**
   * 缩放PixelMap到指定尺寸
   */
  private static async resizePixelMap(
    source: image.PixelMap, 
    targetWidth: number, 
    targetHeight: number
  ): Promise<image.PixelMap> {
    const sourceInfo = await source.getImageInfo();
    const sourceW = sourceInfo.size.width;
    const sourceH = sourceInfo.size.height;
    
    // 读取源像素
    const sourceBuffer = new ArrayBuffer(sourceW * sourceH * 4);
    await source.readPixelsToBuffer(sourceBuffer);
    const sourceData = new Uint8Array(sourceBuffer);
    
    // 创建目标buffer
    const targetBuffer = new ArrayBuffer(targetWidth * targetHeight * 4);
    const targetData = new Uint8Array(targetBuffer);
    
    // 双线性插值缩放
    const xRatio = sourceW / targetWidth;
    const yRatio = sourceH / targetHeight;
    
    for (let y = 0; y < targetHeight; y++) {
      for (let x = 0; x < targetWidth; x++) {
        const srcX = x * xRatio;
        const srcY = y * yRatio;
        
        const x0 = Math.floor(srcX);
        const y0 = Math.floor(srcY);
        const x1 = Math.min(x0 + 1, sourceW - 1);
        const y1 = Math.min(y0 + 1, sourceH - 1);
        
        const xWeight = srcX - x0;
        const yWeight = srcY - y0;
        
        for (let c = 0; c < 4; c++) {
          const v00 = sourceData[(y0 * sourceW + x0) * 4 + c];
          const v10 = sourceData[(y0 * sourceW + x1) * 4 + c];
          const v01 = sourceData[(y1 * sourceW + x0) * 4 + c];
          const v11 = sourceData[(y1 * sourceW + x1) * 4 + c];
          
          const value = 
            v00 * (1 - xWeight) * (1 - yWeight) +
            v10 * xWeight * (1 - yWeight) +
            v01 * (1 - xWeight) * yWeight +
            v11 * xWeight * yWeight;
          
          targetData[(y * targetWidth + x) * 4 + c] = Math.round(value);
        }
      }
    }
    
    // 创建缩放后的PixelMap
    const result = await image.createPixelMap(targetBuffer, {
      size: { width: targetWidth, height: targetHeight },
      pixelFormat: image.PixelMapFormat.RGBA_8888,
      editable: true
    });
    
    return result;
  }

  static getStyleParams(style: FilmStyle): StyleParams {
    const params = new StyleParams();
    
    switch (style) {
      case FilmStyle.CLASSIC_CHROME:
        params.warmthR = 8;
        params.warmthG = 0;
        params.warmthB = -10;
        params.saturation = 192;
        params.contrast = 288;
        break;
      case FilmStyle.PORTRA_400:
        params.warmthR = 12;
        params.warmthG = 4;
        params.warmthB = -6;
        params.saturation = 224;
        params.contrast = 230;
        break;
      case FilmStyle.CCD_WARM:
        params.warmthR = 18;
        params.warmthG = 8;
        params.warmthB = -15;
        params.saturation = 204;
        params.contrast = 243;
        break;
      case FilmStyle.KODAK_GOLD:
        params.warmthR = 15;
        params.warmthG = 5;
        params.warmthB = -12;
        params.saturation = 288;
        params.contrast = 268;
        break;
      case FilmStyle.OLYMPUS_VINTAGE:
        params.warmthR = 10;
        params.warmthG = 3;
        params.warmthB = -10;
        params.saturation = 192;
        params.contrast = 262;
        break;
      case FilmStyle.VELVIA:
        params.warmthR = 8;
        params.warmthG = -3;
        params.warmthB = -5;
        params.saturation = 320;
        params.contrast = 307;
        break;
      default:
        break;
    }
    
    return params;
  }

  private static clamp(value: number): number {
    return value < 0 ? 0 : (value > 255 ? 255 : value);
  }
}
