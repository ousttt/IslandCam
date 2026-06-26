import { image } from '@kit.ImageKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG: string = 'CameraUtils';

/**
 * 相机工具类 —— 提供图片处理相关辅助方法
 */
export class CameraUtils {
  /**
   * 将图片 URI 转为 PixelMap（用于 Image 组件显示缩略图）
   */
  static async uriToPixelMap(uri: string): Promise<image.PixelMap | null> {
    try {
      const source = image.createImageSource(uri);
      const pixelMap = await source.createPixelMap({
        desiredSize: { width: 200, height: 200 } // 缩略图不需要太大
      });
      return pixelMap;
    } catch (err) {
      hilog.error(0x0000, TAG, `URI 转 PixelMap 失败: ${JSON.stringify(err)}`);
      return null;
    }
  }

  /**
   * 格式化倒计时秒数显示（如 3 -> "3"）
   */
  static formatCountdown(seconds: number): string {
    return seconds > 0 ? `${seconds}` : 'GO!';
  }

  /**
   * 生成拍照时间戳文件名
   */
  static generateFileName(): string {
    const now = new Date();
    const timestamp = `${now.getFullYear()}${CameraUtils.pad(now.getMonth() + 1)}${CameraUtils.pad(now.getDate())}_${CameraUtils.pad(now.getHours())}${CameraUtils.pad(now.getMinutes())}${CameraUtils.pad(now.getSeconds())}`;
    return `islandcam_${timestamp}.jpg`;
  }

  private static pad(num: number): string {
    return num < 10 ? `0${num}` : `${num}`;
  }
}
