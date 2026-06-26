import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG: string = 'PhotoSaver';
const LOG_DOMAIN: number = 0xFF00;

/**
 * 照片保存服务 - 使用安全控件方案保存照片到系统相册
 *
 * 由于 ohos.permission.WRITE_IMAGEVIDEO 是受限权限，普通应用无法申请，
 * 因此采用 SaveButton 安全控件方案：
 * - 用户点击 SaveButton 时，系统临时授予应用访问媒体库的权限
 * - API 19 及之前：授权时间窗口为 10 秒
 * - API 20 及之后：授权时间窗口为 1 分钟
 * - 在授权时间内调用 createAsset 创建图片资源
 * - 写入数据的过程不受时间限制
 */
export class PhotoSaver {
  private context: common.UIAbilityContext;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  /**
   * 将照片从源 URI 保存到系统相册
   *
   * @param srcUri 源照片 URI（来自 photoAssetAvailable 回调）
   * @returns 保存成功返回新的 URI，失败返回 null
   */
  async savePhotoToGallery(srcUri: string): Promise<string | null> {
    try {
      hilog.info(LOG_DOMAIN, TAG, `开始保存照片到相册: ${srcUri}`);

      // 1. 从源 URI 读取照片数据
      const photoData: ArrayBuffer = await this.readPhotoData(srcUri);
      if (photoData.byteLength === 0) {
        hilog.error(LOG_DOMAIN, TAG, '读取照片数据失败：数据为空');
        return null;
      }
      hilog.info(LOG_DOMAIN, TAG, `读取照片数据成功，大小: ${photoData.byteLength} bytes`);

      // 2. 创建新的图片资源
      const helper: photoAccessHelper.PhotoAccessHelper = photoAccessHelper.getPhotoAccessHelper(this.context);
      const newUri: string = await helper.createAsset(photoAccessHelper.PhotoType.IMAGE, 'jpg');
      hilog.info(LOG_DOMAIN, TAG, `创建新图片资源: ${newUri}`);

      // 3. 打开新文件并写入数据
      const file: fileIo.File = await fileIo.open(newUri, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE);
      hilog.info(LOG_DOMAIN, TAG, `打开文件成功，fd: ${file.fd}`);

      await fileIo.write(file.fd, photoData);
      hilog.info(LOG_DOMAIN, TAG, '写入照片数据成功');

      await fileIo.close(file.fd);
      hilog.info(LOG_DOMAIN, TAG, '关闭文件成功');

      return newUri;
    } catch (err) {
      hilog.error(LOG_DOMAIN, TAG, `保存照片失败: ${JSON.stringify(err)}`);
      return null;
    }
  }

  /**
   * 将 PixelMap 保存到系统相册
   *
   * @param pixelMap 要保存的 PixelMap 对象
   * @returns 保存成功返回新的 URI，失败返回 null
   */
  async savePixelMapToGallery(pixelMap: image.PixelMap): Promise<string | null> {
    try {
      hilog.info(LOG_DOMAIN, TAG, '开始保存 PixelMap 到相册');

      // 1. 将 PixelMap 转换为 ArrayBuffer
      const packingOptions: image.PackingOption = {
        format: 'image/jpeg',
        quality: 95
      };
      const imagePackerApi: image.ImagePacker = image.createImagePacker();
      const photoData: ArrayBuffer = await imagePackerApi.packing(pixelMap, packingOptions);
      await imagePackerApi.release();

      hilog.info(LOG_DOMAIN, TAG, `PixelMap 转换成功，大小: ${photoData.byteLength} bytes`);

      // 2. 创建新的图片资源
      const helper: photoAccessHelper.PhotoAccessHelper = photoAccessHelper.getPhotoAccessHelper(this.context);
      const newUri: string = await helper.createAsset(photoAccessHelper.PhotoType.IMAGE, 'jpg');
      hilog.info(LOG_DOMAIN, TAG, `创建新图片资源: ${newUri}`);

      // 3. 打开新文件并写入数据
      const file: fileIo.File = await fileIo.open(newUri, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE);
      await fileIo.write(file.fd, photoData);
      await fileIo.close(file.fd);

      hilog.info(LOG_DOMAIN, TAG, '保存 PixelMap 成功');
      return newUri;
    } catch (err) {
      hilog.error(LOG_DOMAIN, TAG, `保存 PixelMap 失败: ${JSON.stringify(err)}`);
      return null;
    }
  }

  /**
   * 从源 URI 读取照片数据
   *
   * @param uri 照片 URI
   * @returns 照片数据的 ArrayBuffer
   */
  private async readPhotoData(uri: string): Promise<ArrayBuffer> {
    try {
      // 打开源文件
      const file: fileIo.File = await fileIo.open(uri, fileIo.OpenMode.READ_ONLY);
      hilog.info(LOG_DOMAIN, TAG, `打开源文件成功，fd: ${file.fd}`);

      // 获取文件大小
      const stat: fileIo.Stat = await fileIo.stat(uri);
      const fileSize: number = stat.size;
      hilog.info(LOG_DOMAIN, TAG, `文件大小: ${fileSize} bytes`);

      // 读取文件内容
      const buffer: ArrayBuffer = new ArrayBuffer(fileSize);
      await fileIo.read(file.fd, buffer);
      await fileIo.close(file.fd);

      return buffer;
    } catch (err) {
      hilog.error(LOG_DOMAIN, TAG, `读取照片数据失败: ${JSON.stringify(err)}`);
      return new ArrayBuffer(0);
    }
  }
}
